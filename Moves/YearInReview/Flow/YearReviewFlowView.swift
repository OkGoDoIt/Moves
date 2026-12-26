import SwiftData
import SwiftUI

/// The year in review, from the Insights row or `moves://year-review/<year>` to the story.
/// 1. Intro: reads the year, says how many questions there are, and takes flight confirmations.
/// 2. Questions: at most five, largest effect first, one per screen, each saved as answered.
/// 3. Check the facts: the headline numbers in a plain list, where a city can be hidden.
/// 4. Story: `YearReviewStoryView`, with a menu back to the answers, the flights, and the classic cards.
/// Answers and confirmations are kept beside the timeline; nothing here writes to the store.
struct YearReviewFlowView: View {
    let year: Int

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: YearReviewSession
    @State private var isShowingClassicCards = false
    @State private var isShowingFlights = false
    @State private var isShowingPhotos = false
    @State private var isShowingFlightVideo = false

    init(year: Int) {
        self.year = year
        _session = State(initialValue: YearReviewSession(year: year))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        .onAppear {
            // The same container Insights reads; the session only ever reads from it.
            session.start(container: modelContext.container)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { session.sceneBecameActive() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .movesReleaseRebuildableMemory)) { _ in
            session.releaseRebuildableMemory()
        }
        .sheet(isPresented: $isShowingClassicCards) {
            InsightsYearReviewSheet(initialDate: classicCardsDate)
        }
        .sheet(isPresented: $isShowingFlights) {
            YearReviewFlightsSheet(session: session)
        }
        .fullScreenCover(isPresented: $isShowingFlightVideo) {
            if let stats = session.stats {
                FlightFilmView(stats: stats)
            }
        }
        .sheet(isPresented: $isShowingPhotos) {
            if let stats = session.stats {
                YearReviewPhotoChoiceSheet(session: session, stats: stats)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .loading:
            ProgressView(YearReviewFlowKey.loading.text())
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .intro:
            YearReviewIntroView(session: session)
        case .questions(let index):
            questionScreen(at: index)
        case .facts:
            YearReviewFactsView(session: session)
        case .ready(let stats):
            YearReviewStoryView(stats: stats, photoChoices: session.photoChoices)
        case .failed(let message):
            failedState(message)
        case .empty:
            emptyState
        }
    }

    @ViewBuilder
    private func questionScreen(at index: Int) -> some View {
        if session.questions.indices.contains(index) {
            let question = session.questions[index]
            YearReviewQuestionView(session: session, question: question)
                // A new screen with its own switches and fields for each question.
                .id(question.id)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func failedState(_ message: String) -> some View {
        ContentUnavailableView {
            Label(YearReviewFlowKey.failedTitle.text(), systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button(YearReviewFlowKey.failedRetry.text()) { session.retry() }
                .buttonStyle(.borderedProminent)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(YearReviewFlowKey.emptyTitle.text(["year": yearText]), systemImage: "calendar")
        } description: {
            Text(YearReviewFlowKey.emptyBody.text())
        }
    }

    // MARK: Bar

    private var yearText: String { YearReviewFlowFormat.year(year) }

    /// "2 of 4" while questions are up, else the year.
    private var title: String {
        if let index = session.currentQuestionIndex {
            return YearReviewFlowKey.progress.text([
                "index": YearReviewFlowFormat.count(index + 1),
                "count": YearReviewFlowFormat.count(session.questions.count),
            ])
        }
        if case .facts = session.phase {
            return YearReviewFlowKey.factsTitle.text()
        }
        return YearReviewFlowKey.title.text(["year": yearText])
    }

    private var isStepping: Bool {
        switch session.phase {
        case .questions, .facts: return true
        default: return false
        }
    }

    private var isShowingStory: Bool {
        if case .ready = session.phase { return true }
        return false
    }

    private var offersFlightsInMenu: Bool {
        switch session.phase {
        case .ready, .empty: return true
        default: return false
        }
    }

    private var currentQuestionID: String? {
        guard let index = session.currentQuestionIndex, session.questions.indices.contains(index) else { return nil }
        return session.questions[index].id
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if isStepping {
                Button {
                    session.back()
                } label: {
                    Label(YearReviewFlowKey.back.text(), systemImage: "chevron.backward")
                }
            } else {
                Button(YearReviewFlowKey.done.text()) { dismiss() }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            if let questionID = currentQuestionID {
                Button(YearReviewFlowKey.skip.text()) { session.skip(questionID: questionID) }
            } else {
                moreMenu
            }
        }
    }

    private var moreMenu: some View {
        Menu {
            if isShowingStory {
                Button {
                    session.reviewAnswers()
                } label: {
                    Label(YearReviewFlowKey.storyReviewAnswers.text(), systemImage: "checklist")
                }
            }
            if isShowingStory, session.stats?.air.flights.isEmpty == false {
                Button {
                    isShowingFlightVideo = true
                } label: {
                    Label(FlightFilmCopyKey.entryTitle.text(), systemImage: "airplane.departure")
                }
            }
            if isShowingStory {
                Button {
                    isShowingPhotos = true
                } label: {
                    Label(YearReviewCopyKey.storyPhotos.text(), systemImage: "photo.on.rectangle")
                }
            }
            if offersFlightsInMenu {
                Button {
                    isShowingFlights = true
                } label: {
                    Label(YearReviewFlowKey.storyFlights.text(), systemImage: "airplane")
                }
            }
            Button {
                isShowingClassicCards = true
            } label: {
                Label(YearReviewFlowKey.storyClassic.text(), systemImage: "photo.on.rectangle.angled")
            }
        } label: {
            Label(YearReviewFlowKey.storyMenu.text(), systemImage: "ellipsis.circle")
        }
    }

    /// The classic gallery opens on this year.
    private var classicCardsDate: Date {
        Calendar.autoupdatingCurrent.date(from: DateComponents(year: year, month: 6, day: 15)) ?? .now
    }
}

// MARK: - Shared pieces

/// The buttons under a screen. Sits above the keyboard when one is up.
struct YearReviewActionBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 10) {
            content
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}

/// The one main button of a screen, as wide as the screen allows.
struct YearReviewPrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

/// A second choice of equal standing under the main button.
struct YearReviewSecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

/// The title and explanation that open a screen, as the first row of its list.
struct YearReviewLead: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !message.isEmpty {
                Text(message)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
    }
}
