import Foundation
import HealthKit
import Observation
import SwiftData

/// One open year in review: what was read, what the person answered, and which screen is up.
///
/// The session never writes to the timeline store. It reads the year once
/// (`YearReviewEngine.loadSource`, on the engine's own context), keeps answers in
/// `YearReviewAnswerStore` and confirmations in `ConfirmedFlightStore`, and asks the engine
/// for numbers from those three values. Each answer is saved as it is given, so closing the
/// sheet or losing the process mid-run loses nothing.
@MainActor
@Observable
final class YearReviewSession {
    enum Phase: Equatable {
        case loading
        case intro
        /// Index into `questions`.
        case questions(Int)
        /// "Check the facts", read from `stats`.
        case facts
        /// The story.
        case ready(YearReviewStats)
        case failed(String)
        case empty
    }

    /// Where a finished computation should leave the person.
    private enum Landing {
        /// As on opening: the story when nothing is left to ask and the facts were accepted.
        case open
        case intro
        case facts
        /// Stay on the screen that is up, unless what changed makes it wrong.
        case keep
    }

    let year: Int
    private(set) var phase: Phase = .loading
    private(set) var flights: [ConfirmedFlight] = []
    private(set) var answers: YearReviewAnswers
    /// Fixed for one run so "2 of 4" holds still; worked out again on the next open, on
    /// "Ask me again", and when the confirmations change.
    private(set) var questions: [YearReviewQuestion] = []
    private(set) var stats: YearReviewStats?
    private(set) var isComputing = false
    /// What the last import or removal of confirmations did, in words.
    private(set) var flightNotice: String?

    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var source: YearReviewSource?
    @ObservationIgnored private var health: YearReviewStats.HealthYear?
    @ObservationIgnored private var healthWasRead = false
    @ObservationIgnored private var hasStarted = false
    /// Only the newest computation may publish.
    @ObservationIgnored private var generation = 0
    /// An answer changed since `stats` was built.
    @ObservationIgnored private var statsAreStale = false
    /// Sticky across superseded computations, so a later request cannot drop an earlier
    /// one's need for a new question list.
    @ObservationIgnored private var needsQuestions = false
    @ObservationIgnored private var landing: Landing = .open

    init(year: Int) {
        self.year = year
        self.answers = YearReviewAnswers(year: year)
    }

    // MARK: Reading

    /// Reads the year. Safe to call every time the sheet's view appears.
    func start(container: ModelContainer) {
        self.container = container
        guard !hasStarted else { return }
        hasStarted = true
        reload()
    }

    func retry() {
        guard container != nil else { return }
        reload()
    }

    /// A read that iOS cut short while the app was away starts again on return.
    func sceneBecameActive() {
        if case .failed = phase { retry() }
    }

    /// The year's rows can be read again; the numbers on screen stay.
    func releaseRebuildableMemory() {
        guard !isComputing else { return }
        source = nil
    }

    private func reload() {
        phase = .loading
        flights = ConfirmedFlightStore.flights(year: year)
        answers = YearReviewAnswerStore.load(year: year)
        refresh(questions: true, landing: .open)
        Task { [weak self] in
            await self?.checkHealthAccess()
        }
    }

    // MARK: Apple Health

    /// True while Moves has never asked for steps and walking distance: the intro offers it.
    private(set) var canAskForHealth = false

    private func checkHealthAccess() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let status = try? await HKHealthStore().statusForAuthorizationRequest(
            toShare: [], read: MovesHealthAuthorization.readTypes)
        canAskForHealth = status == .shouldRequest
    }

    /// Asks Health once, then reads the walking again.
    func askForHealth() {
        Task { [weak self] in
            guard let self else { return }
            try? await HealthKitActivityReader().requestAuthorization()
            await self.checkHealthAccess()
            self.health = nil
            self.healthWasRead = false
            self.refresh(questions: false, landing: .keep)
        }
    }

    // MARK: Moving through the screens

    var currentQuestionIndex: Int? {
        if case .questions(let index) = phase { return index }
        return nil
    }

    /// Intro → the first question, or the facts when there is nothing to ask. A year whose
    /// facts were already accepted goes straight to the story.
    func begin() {
        if !questions.isEmpty {
            phase = .questions(0)
        } else if YearReviewFlowMemo.factsConfirmed(year: year), !statsAreStale, let stats {
            phase = .ready(stats)
        } else {
            showFacts()
        }
    }

    func back() {
        switch phase {
        case .questions(let index):
            phase = index > 0 ? .questions(index - 1) : .intro
        case .facts:
            phase = questions.isEmpty ? .intro : .questions(questions.count - 1)
        default:
            break
        }
    }

    /// Leaves one question unanswered. It counts as seen and is not asked again by itself.
    func skip(questionID: String) {
        answers.markAnswered(questionID)
        saveAnswers()
        advance(from: questionID)
    }

    /// "Skip questions": none is asked, and none comes back until "Ask me again".
    func skipAll() {
        answers.markAnswered(questions.map(\.id))
        saveAnswers()
        showFacts()
    }

    /// "Looks right": on to the story, and straight to it next time.
    func confirmFacts() {
        guard !isComputing, !statsAreStale, let stats else { return }
        YearReviewFlowMemo.setFactsConfirmed(true, year: year)
        phase = .ready(stats)
    }

    /// "Ask me again" and "Review answers": every question returns, each opening on the
    /// earlier answer.
    func reviewAnswers() {
        answers.askAgain()
        saveAnswers()
        YearReviewFlowMemo.setFactsConfirmed(false, year: year)
        phase = .loading
        refresh(questions: true, landing: .intro)
    }

    // MARK: Answers

    func answerFlights(_ choices: [String: Bool], questionID: String) {
        answers.setFlights(choices)
        finishAnswer(questionID)
    }

    func answerTripGroup(id: String, _ answer: YearReviewAnswers.TripGroupAnswer, questionID: String) {
        answers.answerTripGroup(id: id, answer)
        finishAnswer(questionID)
    }

    func answerDrift(leaveOut: Bool, questionID: String) {
        answers.answerDrift(leaveOut: leaveOut)
        finishAnswer(questionID)
    }

    /// `names` is city id → what the field holds; only names that changed are stored.
    func answerCityNames(_ names: [String: String], cities: [YearReviewQuestion.CityName], questionID: String) {
        for city in cities {
            guard let name = names[city.id] else { continue }
            answers.rename(cityID: city.id, to: name, currentName: city.currentName)
        }
        finishAnswer(questionID)
    }

    /// Takes a city off the list, or puts it back, from "Check the facts".
    func setCity(_ id: String, hidden: Bool) {
        answers.setCity(id, hidden: hidden)
        saveAnswers()
        refresh(questions: false, landing: .keep)
    }

    /// The photo the person chose for a city's polaroid; nil goes back to the stock photo.
    /// Changes no number, so nothing is worked out again.
    func setPhoto(cityID: String, assetID: String?) {
        var chosen = answers.cityPhotos ?? [:]
        chosen[cityID] = assetID
        answers.cityPhotos = chosen.isEmpty ? nil : chosen
        YearReviewAnswerStore.save(answers)
    }

    var photoChoices: [String: String] { answers.cityPhotos ?? [:] }

    func restoreAllHiddenCities() {
        answers.hiddenCityIDs = []
        saveAnswers()
        refresh(questions: false, landing: .keep)
    }

    private func finishAnswer(_ questionID: String) {
        answers.markAnswered(questionID)
        saveAnswers()
        advance(from: questionID)
    }

    private func saveAnswers() {
        statsAreStale = true
        YearReviewAnswerStore.save(answers)
    }

    private func advance(from questionID: String) {
        guard let index = questions.firstIndex(where: { $0.id == questionID }) else {
            showFacts()
            return
        }
        if index + 1 < questions.count {
            phase = .questions(index + 1)
        } else {
            showFacts()
        }
    }

    /// The numbers are worked out when they are next shown, not after every answer.
    private func showFacts() {
        phase = .facts
        if statsAreStale || stats == nil {
            refresh(questions: false, landing: .facts)
        }
    }

    // MARK: Confirmed flights

    /// Reads a file of flight confirmations the person chose. The file is outside the
    /// app's container, so it is read inside its security scope.
    func importFlights(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let stored = try ConfirmedFlightStore.importLedger(at: url)
            let outcome = YearReviewFlightImportOutcome.make(stored: stored, year: year)
            // When this year's flights came in, the section's own row says how many.
            if case .added = outcome {
                flightNotice = nil
            } else {
                flightNotice = outcome.message(year: year)
            }
        } catch {
            flightNotice = YearReviewFlowKey.flightsFailed.text(["reason": error.localizedDescription])
        }
        flightsChanged()
    }

    func importFailed(_ error: Error) {
        flightNotice = YearReviewFlowKey.flightsFailed.text(["reason": error.localizedDescription])
    }

    func removeFlights() {
        ConfirmedFlightStore.remove(year: year)
        flightNotice = nil
        flightsChanged()
    }

    private func flightsChanged() {
        flights = ConfirmedFlightStore.flights(year: year)
        statsAreStale = true
        refresh(questions: true, landing: .keep)
    }

    // MARK: Numbers

    /// Works out the numbers (and, when asked, the questions) off the main actor from the
    /// values as they are now, then lands on a screen. A newer request supersedes this one.
    private func refresh(questions wantsQuestions: Bool, landing newLanding: Landing) {
        needsQuestions = needsQuestions || wantsQuestions
        landing = newLanding
        generation += 1
        let token = generation
        isComputing = true
        Task { [weak self] in
            await self?.compute(token: token)
        }
    }

    private func compute(token: Int) async {
        do {
            let source = try await loadedSource()
            guard generation == token else { return }
            let currentFlights = self.flights
            let currentAnswers = self.answers
            let includesQuestions = needsQuestions
            let result = await Task.detached(priority: .userInitiated) {
                YearReviewBuilt.make(
                    source: source,
                    flights: currentFlights,
                    answers: currentAnswers,
                    includesQuestions: includesQuestions
                )
            }.value
            guard generation == token else { return }
            var built = result.stats
            built.health = await loadedHealth()
            guard generation == token else { return }
            stats = built
            statsAreStale = false
            if let fresh = result.questions {
                questions = fresh
                needsQuestions = false
            }
            isComputing = false
            land(built)
        } catch {
            guard generation == token else { return }
            isComputing = false
            phase = .failed(error.localizedDescription)
        }
    }

    /// Health's walking for the year, read once per session: answers never change it.
    private func loadedHealth() async -> YearReviewStats.HealthYear? {
        if let health { return health }
        if healthWasRead { return nil }
        let loaded = await YearReviewHealthLoader.load(year: year)
        health = loaded
        healthWasRead = true
        return loaded
    }

    private func loadedSource() async throws -> YearReviewSource {
        if let source { return source }
        guard let container else { throw CancellationError() }
        let loaded = try await YearReviewEngine.loadSource(from: container, year: year)
        source = loaded
        return loaded
    }

    private func land(_ stats: YearReviewStats) {
        if stats.hasNothingToShow {
            phase = .empty
            return
        }
        switch landing {
        case .open:
            phase = openingPhase(stats)
        case .intro:
            phase = .intro
        case .facts:
            phase = .facts
        case .keep:
            switch phase {
            case .loading, .empty, .failed:
                phase = openingPhase(stats)
            case .intro:
                break
            case .questions:
                // The list was worked out again; the old index no longer means anything.
                phase = .intro
            case .facts:
                if needsToAsk { phase = .intro }
            case .ready:
                phase = needsToAsk ? .intro : .ready(stats)
            }
        }
    }

    /// A question the person has not seen yet.
    private var needsToAsk: Bool {
        questions.contains { !answers.answeredQuestionIDs.contains($0.id) }
    }

    private func openingPhase(_ stats: YearReviewStats) -> Phase {
        if questions.isEmpty, YearReviewFlowMemo.factsConfirmed(year: year) {
            return .ready(stats)
        }
        return .intro
    }
}

/// What one computation hands back to the session.
private struct YearReviewBuilt: Sendable {
    var stats: YearReviewStats
    var questions: [YearReviewQuestion]?

    static func make(
        source: YearReviewSource,
        flights: [ConfirmedFlight],
        answers: YearReviewAnswers,
        includesQuestions: Bool
    ) -> YearReviewBuilt {
        let stats = YearReviewEngine.stats(for: source, flights: flights, answers: answers)
        let questions = includesQuestions
            ? YearReviewEngine.questions(for: source, flights: flights, answers: answers)
            : nil
        return YearReviewBuilt(stats: stats, questions: questions)
    }
}
