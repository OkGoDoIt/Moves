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

// MARK: - Polaroid photos

/// The polaroids' photos, from the story's menu: each city shows its stock photo first, then
/// the photos the person took there; a tap puts that one on the polaroid. Nothing is taken
/// from the library unless it is tapped here.
struct YearReviewPhotoChoiceSheet: View {
    let session: YearReviewSession
    let stats: YearReviewStats
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(YearReviewAssets.photoCities(stats)) { city in
                    Section {
                        YearReviewCityPhotoGrid(session: session, city: city, stats: stats)
                            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                    } header: {
                        Text(city.name)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(YearReviewFlowKey.photosTitle.text())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(YearReviewFlowKey.done.text()) { dismiss() }
                }
            }
        }
    }
}

/// One city's choices: the stock photo, then up to `YearReviewTuning.photosPerCity` of the
/// person's own from there, three across.
private struct YearReviewCityPhotoGrid: View {
    let session: YearReviewSession
    let city: YearReviewStats.City
    let stats: YearReviewStats

    @State private var stock: UIImage?
    @State private var thumbnails: [String: UIImage] = [:]
    /// Photos the library no longer has, or cannot show without access: left out.
    @State private var missing: Set<String> = []
    @State private var isLoading = true
    @State private var chosen: String?

    private var shownIDs: [String] { city.photoAssetIDs.filter { !missing.contains($0) } }

    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: columns, spacing: 6) {
                tile(image: stock, isChosen: chosen == nil, label: YearReviewFlowKey.photosStock.text()) {
                    choose(nil)
                }
                ForEach(shownIDs, id: \.self) { id in
                    tile(image: thumbnails[id], isChosen: chosen == id, label: nil) {
                        choose(id)
                    }
                }
            }
            if !isLoading, shownIDs.isEmpty {
                Text(YearReviewFlowKey.photosNone.text(["city": city.name]))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            chosen = session.photoChoices[city.id]
            stock = await YearReviewCityPhotos.image(for: city, in: stats)
            for id in city.photoAssetIDs where thumbnails[id] == nil {
                if let image = await PhotoThumbnailLoader.image(for: id, targetSize: CGSize(width: 240, height: 240)) {
                    thumbnails[id] = image
                } else {
                    missing.insert(id)
                }
            }
            isLoading = false
        }
    }

    private func choose(_ id: String?) {
        chosen = id
        session.setPhoto(cityID: city.id, assetID: id)
    }

    private func tile(image: UIImage?, isChosen: Bool, label: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Color(.secondarySystemFill)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ProgressView()
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if let label {
                        Text(label)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(5)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isChosen {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.accentColor)
                            .padding(5)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: isChosen ? 3 : 0)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
