import SwiftUI
import UniformTypeIdentifiers

/// The first screen: what is about to happen, how many questions, and the flight confirmations.
struct YearReviewIntroView: View {
    let session: YearReviewSession
    @State private var flightActions = YearReviewFlightActions()

    var body: some View {
        List {
            Section {
                YearReviewLead(
                    title: YearReviewFlowKey.introTitle.text(["year": YearReviewFlowFormat.year(session.year)]),
                    // Why the questions matter, said only when there are some.
                    message: session.questions.isEmpty ? "" : YearReviewFlowKey.introBody.text()
                )
            }
            Section {
                Label(questionCountText, systemImage: questionCountSymbol)
                    .font(.callout.weight(.medium))
            }
            YearReviewFlightsSection(session: session, actions: $flightActions)
            if session.canAskForHealth {
                Section {
                    Button {
                        session.askForHealth()
                    } label: {
                        Label(YearReviewFlowKey.healthAsk.text(), systemImage: "figure.walk")
                    }
                } header: {
                    Text(YearReviewFlowKey.healthHeader.text())
                } footer: {
                    Text(YearReviewFlowKey.healthFooter.text())
                }
            }
        }
        .listStyle(.insetGrouped)
        .modifier(YearReviewFlightPresentations(session: session, actions: $flightActions))
        .safeAreaInset(edge: .bottom) {
            YearReviewActionBar {
                YearReviewPrimaryButton(title: startTitle) { session.begin() }
                    .disabled(session.isComputing)
                if !session.questions.isEmpty {
                    Button(YearReviewFlowKey.introSkip.text()) { session.skipAll() }
                        .disabled(session.isComputing)
                        .padding(.vertical, 4)
                }
            }
        }
    }

    private var questionCountText: String {
        let count = session.questions.count
        if count == 0 { return YearReviewFlowKey.introQuestionsNone.text() }
        return YearReviewFlowKey.counted(count, one: .introQuestionsOne, other: .introQuestionsOther)
    }

    private var questionCountSymbol: String {
        session.questions.isEmpty ? "checkmark.circle" : "questionmark.bubble"
    }

    private var startTitle: String {
        session.questions.isEmpty ? YearReviewFlowKey.introSeeStory.text() : YearReviewFlowKey.introStart.text()
    }
}

// MARK: - Confirmed flights

/// Which of the flights section's presentations is up. Owned by the screen that shows the
/// section, so the file picker and the confirmation hang off the list, not off a row.
struct YearReviewFlightActions: Equatable {
    var isChoosingFile = false
    var isConfirmingRemoval = false
}

/// "Confirmed flights": how many are in, with Replace and Remove, or the offer to add them.
struct YearReviewFlightsSection: View {
    let session: YearReviewSession
    @Binding var actions: YearReviewFlightActions

    var body: some View {
        Section {
            if session.flights.isEmpty {
                Button {
                    actions.isChoosingFile = true
                } label: {
                    Label(YearReviewFlowKey.flightsAdd.text(), systemImage: "airplane.circle")
                }
            } else {
                Label(flightCountText, systemImage: "airplane")
                Button(YearReviewFlowKey.flightsReplace.text()) {
                    actions.isChoosingFile = true
                }
                Button(YearReviewFlowKey.flightsRemove.text(), role: .destructive) {
                    actions.isConfirmingRemoval = true
                }
            }
            if let notice = session.flightNotice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text(YearReviewFlowKey.flightsHeader.text())
        } footer: {
            // What the file looks like matters only until one is in.
            if session.flights.isEmpty {
                Text(YearReviewFlowKey.flightsExplainer.text())
            }
        }
    }

    private var flightCountText: String {
        YearReviewFlowKey.counted(session.flights.count, one: .flightsCountOne, other: .flightsCountOther)
    }
}

/// The file picker and the removal confirmation for `YearReviewFlightsSection`.
struct YearReviewFlightPresentations: ViewModifier {
    let session: YearReviewSession
    @Binding var actions: YearReviewFlightActions

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: $actions.isChoosingFile,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { session.importFlights(from: url) }
                case .failure(let error):
                    session.importFailed(error)
                }
            }
            .confirmationDialog(
                YearReviewFlowKey.flightsRemoveTitle.text(["year": YearReviewFlowFormat.year(session.year)]),
                isPresented: $actions.isConfirmingRemoval,
                titleVisibility: .visible
            ) {
                Button(YearReviewFlowKey.flightsRemove.text(), role: .destructive) {
                    session.removeFlights()
                }
                Button(YearReviewFlowKey.cancel.text(), role: .cancel) {}
            } message: {
                Text(YearReviewFlowKey.flightsRemoveBody.text())
            }
    }
}

/// The flights section on its own, opened from the story's menu.
struct YearReviewFlightsSheet: View {
    let session: YearReviewSession
    @Environment(\.dismiss) private var dismiss
    @State private var flightActions = YearReviewFlightActions()

    var body: some View {
        NavigationStack {
            List {
                YearReviewFlightsSection(session: session, actions: $flightActions)
            }
            .listStyle(.insetGrouped)
            .modifier(YearReviewFlightPresentations(session: session, actions: $flightActions))
            .navigationTitle(YearReviewFlowKey.flightsHeader.text())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(YearReviewFlowKey.done.text()) { dismiss() }
                }
            }
        }
    }
}
