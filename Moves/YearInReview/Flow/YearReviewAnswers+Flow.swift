import Foundation

// The pure pieces of the flow: how an answer changes `YearReviewAnswers`, what an import
// of confirmations amounted to, and how a link names a year. Nothing here reads a store,
// so `YearReviewFlowTests` covers it without the data layer.

extension YearReviewAnswers {
    /// Counts or leaves out one flight Moves asked about.
    mutating func setFlight(_ id: String, counted: Bool) {
        flights[id] = counted
    }

    /// Stores every switch of the flights screen, including the ones left as they were, so
    /// a later change of the default does not change what the person saw and accepted.
    mutating func setFlights(_ choices: [String: Bool]) {
        for (id, counted) in choices {
            flights[id] = counted
        }
    }

    mutating func answerTripGroup(id: String, _ answer: TripGroupAnswer) {
        tripGroups[id] = answer
    }

    mutating func answerDrift(leaveOut: Bool) {
        leavesOutDrift = leaveOut
    }

    /// Keeps the person's own name for a city. A blank name, or the name already shown, is
    /// not an answer and changes nothing. Returns whether a name was stored.
    @discardableResult
    mutating func rename(cityID: String, to name: String, currentName: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard trimmed != currentName.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        cityNames[cityID] = trimmed
        return true
    }

    mutating func setCity(_ id: String, hidden: Bool) {
        if hidden {
            hiddenCityIDs.insert(id)
        } else {
            hiddenCityIDs.remove(id)
        }
    }

    /// Answered or skipped: either way the question is not asked again by itself.
    mutating func markAnswered(_ questionID: String) {
        answeredQuestionIDs.insert(questionID)
    }

    mutating func markAnswered(_ questionIDs: [String]) {
        answeredQuestionIDs.formUnion(questionIDs)
    }

    /// Lets every question be asked again. What was answered before stays, so each screen
    /// opens on the earlier answer.
    mutating func askAgain() {
        answeredQuestionIDs = []
    }
}

extension YearReviewQuestion.FlightCandidate {
    /// What the switch shows before the person touches it.
    func isCounted(in answers: YearReviewAnswers) -> Bool {
        answers.flights[id] ?? countedByDefault
    }
}

extension YearReviewStats {
    /// A year with no movement, no stay, and no flight has no story to tell.
    var hasNothingToShow: Bool {
        activeDays == 0 && cities.isEmpty && countries.isEmpty && air.flights.isEmpty && totalMeters <= 0
    }
}

/// What importing a file of confirmations amounted to for the year on screen.
enum YearReviewFlightImportOutcome: Equatable, Sendable {
    case added(Int)
    /// The file had flights, none of them in this year.
    case otherYearsOnly
    case nothingFound

    /// `stored` is year → flights stored, as `ConfirmedFlightStore.importLedger` reports it.
    static func make(stored: [Int: Int], year: Int) -> YearReviewFlightImportOutcome {
        let count = stored[year] ?? 0
        if count > 0 { return .added(count) }
        return stored.values.contains { $0 > 0 } ? .otherYearsOnly : .nothingFound
    }

    func message(year: Int) -> String {
        let yearText = YearReviewFlowFormat.year(year)
        switch self {
        case .added(let count):
            return YearReviewFlowKey.counted(
                count, one: .flightsImportedOne, other: .flightsImportedOther, ["year": yearText]
            )
        case .otherYearsOnly:
            return YearReviewFlowKey.flightsImportedOtherYears.text(["year": yearText])
        case .nothingFound:
            return YearReviewFlowKey.flightsImportedNone.text()
        }
    }
}

/// `moves://year-review` and `moves://year-review/<year>`.
enum YearReviewDeepLink {
    static let host = "year-review"

    /// The year the link names, or 0 when it names none: the caller then uses the year
    /// Insights is showing.
    static func year(from url: URL) -> Int {
        guard let raw = url.pathComponents.dropFirst().first, let year = Int(raw),
              (1900...9999).contains(year) else { return 0 }
        return year
    }

    /// The year to open for a request: the one asked for, else the one selected in Insights,
    /// else the current one.
    static func resolvedYear(requested: Int, selected: Int?, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> Int {
        if requested > 0 { return requested }
        return selected ?? calendar.component(.year, from: now)
    }
}

/// The sheet's identity, so Insights presents the flow with `.sheet(item:)`.
struct YearReviewPresentation: Identifiable, Equatable, Sendable {
    let year: Int
    var id: Int { year }
}

/// Remembers that the person looked over a year's facts and said they were right, so the
/// next open goes straight to the story. Kept in UserDefaults, beside the answers.
enum YearReviewFlowMemo {
    private static func key(_ year: Int) -> String { "yearReview.factsConfirmed.\(year)" }

    static func factsConfirmed(year: Int, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key(year))
    }

    static func setFactsConfirmed(_ confirmed: Bool, year: Int, defaults: UserDefaults = .standard) {
        if confirmed {
            defaults.set(true, forKey: key(year))
        } else {
            defaults.removeObject(forKey: key(year))
        }
    }
}
