//
//  MovesDetailViews.swift
//  Raul
//
//  Place and move detail screens extracted from ContentView.
//

import CoreTransferable
import Foundation
import MapKit
import SwiftData
import SwiftUI

struct PlaceMapDetailView: View {
    @EnvironmentObject private var undoController: AppUndoController
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.timelineEditController) private var editController
    @Bindable var place: VisitPlace
    @AppStorage(MapMarkerDisplaySettings.showsBigMarkersKey) private var showsBigMarkers = false

    @State private var camera: MapCameraPosition
    @State private var draftLabel: String
    @State private var draftComment: String
    @State private var namingModel = PlaceNamingModel()
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case name
        case remarks
    }
    @State private var isConfirmingDeletion = false
    @State private var isDeleting = false
    @State private var deleteErrorMessage = ""
    @State private var isShowingDeleteError = false
    /// Stays on the timeline under this stay's learned place, this one included.
    @State private var savedPlaceVisitCount: Int?

    init(place: VisitPlace) {
        self.place = place
        _draftLabel = State(initialValue: Self.currentName(of: place) ?? "")
        _draftComment = State(initialValue: place.comment ?? "")
        _camera = State(initialValue: .region(
            MKCoordinateRegion(
                center: place.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
            )
        ))
    }

    var body: some View {
        GeometryReader { proxy in
            if #available(iOS 27.1, *) {
                MovesDetailArrangement {
                    placeMap
                } controls: {
                    placeControls
                }
            } else if LandscapeLayoutSettings.usesSplitLayout(proxy.size) {
                LandscapeSplitView {
                    placeMap
                } controlPane: {
                    ScrollView {
                        VStack(spacing: 8) {
                            HStack {
                                Spacer()
                                LandscapePaneSideButton()
                            }
                            placeControls
                        }
                        .padding(12)
                    }
                    .scrollIndicators(.hidden)
                    .contentMargins(.bottom, MovesChromeMetrics.detailOverlayTabBarClearance, for: .scrollContent)
                }
                .safeAreaPadding(.horizontal, 12)
                .safeAreaPadding(.bottom, 8)
            } else {
                placeMap
                    .safeAreaBar(edge: .bottom, spacing: 0) {
                        placeControls
                            .detailMapOverlayChrome(bottomInset: proxy.safeAreaInsets.bottom)
                    }
            }
        }
        .navigationTitle(placeTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: focusedField) { previous, _ in
            // Name and remarks save when the field is left; the Undo pill takes a name back.
            switch previous {
            case .name:
                saveLabel()
                namingModel.fieldQuery = ""
            case .remarks: saveComment()
            case nil: break
            }
        }
        .task(id: place.knownPlace?.id) {
            savedPlaceVisitCount = countSavedPlaceVisits()
        }
        .onChange(of: Self.currentName(of: place)) { _, name in
            if focusedField != .name { draftLabel = name ?? "" }
        }
        .onDisappear {
            // A draft still being typed is kept, after the pop rather than during it.
            let field = focusedField
            guard field != nil else { return }
            Task { @MainActor in
                guard !place.isDeleted, place.modelContext != nil else { return }
                if field == .remarks { saveComment() }
                if field == .name { saveLabel() }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    isConfirmingDeletion = true
                } label: {
                    Label("Delete place", systemImage: "trash")
                }
                .disabled(isDeleting)
            }
        }
        .confirmationDialog(
            "Delete Place?",
            isPresented: $isConfirmingDeletion,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deletePlace()
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes this place from the timeline. You can undo the deletion afterwards.")
        }
        .alert("Could Not Delete Place", isPresented: $isShowingDeleteError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteErrorMessage)
        }
    }

    private var placeMap: some View {
        Map(position: $camera) {
            if showsBigMarkers {
                Marker(place.displayTitle, coordinate: place.coordinate)
                    .tint(MovesPalette.place)
            } else {
                Annotation(place.displayTitle, coordinate: place.coordinate, anchor: .center) {
                    MapLocationDot(tint: MovesPalette.place)
                }
            }
            // A map that shows the blue dot keeps asking for the live position.
            if scenePhase != .background { UserAnnotation() }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
    }

    /// The stay's name as the timeline shows it: the person's own label, then the learned place.
    private static func currentName(of place: VisitPlace) -> String? {
        if let label = place.userLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
            return label
        }
        if let known = place.knownPlace?.name.trimmingCharacters(in: .whitespacesAndNewlines), !known.isEmpty {
            return known
        }
        return nil
    }

    private var placeTitle: String {
        Self.currentName(of: place) ?? place.displayTitle
    }

    private var needsName: Bool {
        TimelinePlaceNaming.needsName(place)
    }

    /// "8:15 AM – 8:43 AM · 28m", or "Since 8:15 AM · 3h 2m" while the stay goes on.
    private var stayText: String {
        // On the stay's own clock, wherever the phone is now.
        var clock = Date.FormatStyle(date: .omitted, time: .shortened)
        clock.timeZone = place.placeTimeZone
        let arrival = place.arrivalDate.formatted(clock)
        guard let departure = place.departureDate else {
            let duration = DurationFormatter.text(for: max(Date.now.timeIntervalSince(place.arrivalDate), 0))
            return String(localized: "Since \(arrival) · \(duration)")
        }
        let left = departure.formatted(clock)
        let duration = DurationFormatter.text(for: max(departure.timeIntervalSince(place.arrivalDate), 0))
        return "\(arrival) – \(left) · \(duration)"
    }

    /// The same naming form as the Places tab: name, one-tap labels, nearby names, and
    /// the saved place this stay counts toward. Every pick names this stay only.
    private var placeControls: some View {
        VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(stayText)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(Color.primary.opacity(0.8))
                    if let autoLabel = PlaceDisplayNamer.meaningful(place.autoLabel), autoLabel != placeTitle {
                        Text(autoLabel)
                            .font(.system(.footnote, design: .rounded).weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    PlaceFormCaption(needsName ? String(localized: "Name this place") : String(localized: "Name"))
                    TextField(needsName ? place.displayTitle : String(localized: "Name"), text: $draftLabel)
                        .font(.system(.body, design: .rounded))
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($focusedField, equals: .name)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(MovesPalette.textFieldBackground.opacity(0.92))
                        )
                        .onSubmit { focusedField = nil }
                        .onChange(of: draftLabel) { _, text in
                            // What is typed narrows the nearby names below.
                            guard focusedField == .name else { return }
                            namingModel.fieldQuery = text == Self.currentName(of: place) ? "" : text
                        }
                        .accessibilityLabel(String(localized: "Place name"))
                    savedPlaceLine
                }

                VStack(alignment: .leading, spacing: 8) {
                    PlaceFormCaption(String(localized: "This is"))
                    PlaceLabelChipRow(
                        options: PlaceLabelChipRow.presets,
                        selected: Self.currentName(of: place),
                        hint: String(localized: "Names this visit"),
                        onPick: { label in
                            draftLabel = label
                            saveLabel()
                            focusedField = nil
                        }
                    )
                    // Inside the panel the chips scroll under its edge, not past it.
                    .clipped()
                }

                VStack(alignment: .leading, spacing: 8) {
                    PlaceFormCaption(String(localized: "Nearby"))
                    PlaceNamingChipRow(
                        model: namingModel,
                        coordinate: place.coordinate,
                        accuracy: place.horizontalAccuracy,
                        selectedID: selectedNearbyID,
                        onPick: { candidate in
                            defer { focusedField = nil }
                            guard candidate.id != selectedNearbyID else {
                                draftLabel = Self.currentName(of: place) ?? ""
                                return
                            }
                            // The pick is the name now, so leaving the field has nothing left to save.
                            draftLabel = candidate.name
                            editController?.applyCandidate(candidate, to: place)
                        },
                        onUseTyped: { text in
                            draftLabel = text
                            saveLabel()
                            focusedField = nil
                        }
                    )
                }

                TextField(String(localized: "Remarks"), text: $draftComment, axis: .vertical)
                    .textInputAutocapitalization(.sentences)
                    .lineLimit(1...4)
                    .focused($focusedField, equals: .remarks)
                    .font(.system(.body, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(MovesPalette.textFieldBackground.opacity(0.92))
                    )
                    .accessibilityLabel(String(localized: "Place remarks"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface()
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(String(localized: "Done")) { focusedField = nil }
            }
        }
    }

    /// Under the name: the saved place this stay counts toward, which opens that place.
    /// While a different name is typed it says the saved place stays as it is.
    @ViewBuilder
    private var savedPlaceLine: some View {
        if let known = place.knownPlace, let count = savedPlaceVisitCount {
            if isTypingNewName(for: known), count > 1 {
                Label {
                    Text("Renames this visit only. \(known.name) keeps its ^[\(count - 1) other visit](inflect: true).")
                } icon: {
                    Image(systemName: "info.circle")
                }
                .font(.system(.footnote, design: .rounded).weight(.medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                NavigationLink {
                    PlaceDetailView(placeID: known.id)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: KnownPlaceCategory(stored: known.category)?.symbolName ?? "mappin.and.ellipse")
                            .foregroundStyle(MovesPalette.place)
                        // Wraps rather than cutting off the visit count at large text sizes.
                        Text("\(known.name) · ^[\(count) visit](inflect: true)")
                            .foregroundStyle(Color.primary.opacity(0.8))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.right")
                            .font(.system(.caption2, design: .rounded).weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                    .font(.system(.footnote, design: .rounded).weight(.medium))
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(String(localized: "Opens this place"))
            }
        }
    }

    /// The nearby chip that is this stay now: its saved place, or the Apple place it was
    /// named after (that chip keeps Apple's id until the list loads again).
    private var selectedNearbyID: String? {
        let chips = namingModel.chips
        if let known = place.knownPlace {
            let knownID = NearbyPlaceCandidate.knownPlaceID(known.id)
            if chips.contains(where: { $0.id == knownID }) { return knownID }
        }
        guard let name = Self.currentName(of: place) else { return nil }
        let key = PlaceDisplayNamer.folded(name)
        return chips.first { PlaceDisplayNamer.folded($0.name) == key }?.id
    }

    /// Whether the Name field holds a name other than the saved place's.
    private func isTypingNewName(for known: KnownPlace) -> Bool {
        guard focusedField == .name, let typed = PlaceDisplayNamer.meaningful(draftLabel) else { return false }
        return PlaceDisplayNamer.folded(typed) != PlaceDisplayNamer.folded(known.name)
    }

    private func countSavedPlaceVisits() -> Int? {
        guard let identifier = place.knownPlace?.id else { return nil }
        let descriptor = FetchDescriptor<VisitPlace>(
            predicate: #Predicate { $0.knownPlace?.id == identifier && $0.dayTimeline != nil }
        )
        return try? modelContext.fetchCount(descriptor)
    }

    /// Names the stay through the same correction path as the timeline, so it learns the
    /// place and the Undo pill can take it back.
    private func saveLabel() {
        let trimmed = draftLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != Self.currentName(of: place) else {
            draftLabel = Self.currentName(of: place) ?? ""
            return
        }
        if let editController {
            editController.applyRename(to: place, name: trimmed)
        } else {
            place.userLabel = trimmed
            try? modelContext.save()
        }
    }

    private func saveComment() {
        let trimmed = draftComment.trimmingCharacters(in: .whitespacesAndNewlines)
        let value: String? = trimmed.isEmpty ? nil : trimmed
        guard value != place.comment else { return }
        place.comment = value

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            draftComment = place.comment ?? ""
            print("Failed to save place remarks: \(error.localizedDescription)")
        }
    }

    private func deletePlace() {
        guard !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }

        let undoPayload = TimelineDeletedPlacePayload(place: place)
        let undoManager = undoController.manager
        // Undo restores from the payload; SwiftData's own undo of a delete can crash.
        let contextUndoManager = modelContext.undoManager
        modelContext.undoManager = nil
        defer { modelContext.undoManager = contextUndoManager }

        SwiftDataTimelineRepository(modelContext: modelContext).recordRemoval(of: place)
        place.keepPhotosOnDay()
        modelContext.delete(place)
        do {
            try modelContext.save()
            undoManager.registerUndo(withTarget: modelContext) { context in
                context.restoreWithoutUndo(undoPayload)
            }
            undoManager.setActionName("Delete Place")
            dismiss()
        } catch {
            modelContext.rollback()
            deleteErrorMessage = error.localizedDescription
            isShowingDeleteError = true
        }
    }
}

struct MoveMapDetailView: View {
    /// "2026-11-03-1622" for a trip file name, on `zone`'s clock.
    static func exportFilenameTimestamp(_ date: Date, in zone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return formatter.string(from: date)
    }

    @EnvironmentObject private var undoController: AppUndoController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var segment: MoveSegment
    @AppStorage(MapMarkerDisplaySettings.showsBigMarkersKey) private var showsBigMarkers = false
    @AppStorage(MapRouteShadingSettings.shadeRoutesBySpeedKey) private var shadeRoutesBySpeed = true
    @AppStorage(RouteSnappingLevel.storageKey) private var snappingLevel = RouteSnappingLevel.normal.rawValue

    @State private var camera: MapCameraPosition
    @State private var routeCoordinates: [CLLocationCoordinate2D]
    @State private var moveGPXShareFile: GPXShareFile?
    @State private var draftComment: String
    @State private var isShowingTransportPicker = false
    @State private var isEditingManualRoute = false
    @State private var manualRouteDrag: ManualRouteDragState?
    @State private var routeBeforeManualDrag: [CLLocationCoordinate2D] = []
    @State private var manualRouteWaypointCoordinates: [CLLocationCoordinate2D] = []
    @State private var activeManualRouteWaypointIndex: Int?
    @State private var liveManualRouteMatchTask: Task<Void, Never>?
    @State private var routeWorkTask: Task<Void, Never>?
    @State private var manualRouteDragRevision = 0
    @State private var isIgnoringCurrentManualRouteGesture = false
    @State private var isSavingManualRoute = false
    @State private var isWaitingForDirections = false
    @State private var isConfirmingDeletion = false
    @State private var isDeleting = false
    @State private var deleteErrorMessage = ""
    @State private var isShowingDeleteError = false
    @State private var isShowingHealthOpenError = false
    @State private var isShowingRecordedLocations = false
    @State private var focusedPart: Int?
    @Environment(\.timelineItemActions) private var actions

    private var activeRenderedRoute: RenderedRoute {
        RenderedRoute.make(from: segment, coordinates: routeCoordinates)
    }

    private var routeRefreshKey: String {
        let start = Int(segment.timelineStartDate.timeIntervalSince1970.rounded())
        let end = Int(segment.endDate.timeIntervalSince1970.rounded())
        let sampleKey = segment.samples
            .sorted(by: { lhs, rhs in
                if lhs.timestamp != rhs.timestamp { return lhs.timestamp < rhs.timestamp }
                if lhs.dedupeKey != rhs.dedupeKey { return lhs.dedupeKey < rhs.dedupeKey }
                if lhs.sourceRawValue != rhs.sourceRawValue { return lhs.sourceRawValue < rhs.sourceRawValue }
                if lhs.latitude != rhs.latitude { return lhs.latitude < rhs.latitude }
                return lhs.longitude < rhs.longitude
            })
            .map { sample in
                "\(Int(sample.timestamp.timeIntervalSince1970.rounded()))|\(sample.sourceRawValue)|\(Int((sample.latitude * 10_000).rounded()))|\(Int((sample.longitude * 10_000).rounded()))"
            }
            .joined(separator: ",")

        return "\(segment.id.uuidString)|\(segment.transportMode.rawValue)|\(segment.routeMatchPolicyRaw)|\(snappingLevel)|\(start)|\(end)|\(sampleKey)"
    }

    /// `focusedPart`: for a trip in parts, the part to open on (the walk, not the ride).
    init(segment: MoveSegment, focusedPart: Int? = nil) {
        self.segment = segment
        let all = MoveRouteGeometry.rawCoordinates(for: segment)
        let signature = MoveRouteGeometry.cacheSignature(for: segment, fallback: all)
        let initialRoute = segment.manualRouteCoordinates ?? segment.cachedRouteCoordinates(for: signature) ?? all
        let focus = focusedPart.flatMap { segment.modeParts.indices.contains($0) ? $0 : nil }
        let framed = focus.flatMap { index in
            RenderedRoute.make(from: segment, coordinates: initialRoute).partRoutes
                .first { $0.partIndex == index }?.coordinates
        } ?? initialRoute

        _camera = State(initialValue: .region(MapRegionFactory.region(for: framed)))
        _routeCoordinates = State(initialValue: initialRoute)
        _draftComment = State(initialValue: segment.comment ?? "")
        _focusedPart = State(initialValue: focus)
    }

    /// The part shown, while the trip still has it; nil for the whole trip.
    private var focus: Int? {
        guard let focusedPart, segment.modeParts.indices.contains(focusedPart) else { return nil }
        return focusedPart
    }

    private var focusedTripPart: TripModePart? {
        focus.map { segment.modeParts[$0] }
    }

    /// The mode the toolbar button shows and changes: the part's, or the trip's.
    private var displayedMode: TransportMode {
        focusedTripPart?.mode ?? segment.transportMode
    }

    /// The trip's line, as one line per part when it has parts, so the shown part stands out.
    private var drawnLines: [RenderedRoute] {
        segment.modeParts.isEmpty ? [activeRenderedRoute] : activeRenderedRoute.partRoutes
    }

    private func emphasis(of line: RenderedRoute) -> Double {
        guard let focus, let index = line.partIndex else { return 1 }
        return index == focus ? 1 : 0.32
    }

    private func frameFocus() {
        let coordinates = focus.flatMap { index in drawnLines.first { $0.partIndex == index }?.coordinates }
            ?? routeCoordinates
        guard !coordinates.isEmpty else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            camera = .region(MapRegionFactory.region(for: coordinates))
        }
    }

    var body: some View {
        GeometryReader { proxy in
            if #available(iOS 27.1, *) {
                MovesDetailArrangement {
                    moveMap
                } controls: {
                    moveControls
                }
            } else if LandscapeLayoutSettings.usesSplitLayout(proxy.size) {
                LandscapeSplitView {
                    moveMap
                } controlPane: {
                    ScrollView {
                        VStack(spacing: 8) {
                            HStack {
                                Spacer()
                                LandscapePaneSideButton()
                            }
                            moveControls
                        }
                        .padding(12)
                    }
                    .scrollIndicators(.hidden)
                    .contentMargins(.bottom, MovesChromeMetrics.detailOverlayTabBarClearance, for: .scrollContent)
                }
                .safeAreaPadding(.horizontal, 12)
                .safeAreaPadding(.bottom, 8)
            } else {
                moveMap
                    .safeAreaBar(edge: .bottom, spacing: 0) {
                        moveControls
                            .detailMapOverlayChrome(bottomInset: proxy.safeAreaInsets.bottom)
                    }
            }
        }
        .navigationTitle("Move")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button {
                    isShowingTransportPicker = true
                } label: {
                    Image(systemName: displayedMode.symbolName)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(in: Circle())
                }
                .buttonStyle(.glass)
                .popover(isPresented: $isShowingTransportPicker, attachmentAnchor: .point(.bottom), arrowEdge: .top) {
                    transportModePickerContent
                }
                .help("Transport mode")
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                    if segment.usesHealthWorkoutRoute {
                        Button {
                            openAppleHealth()
                        } label: {
                            Label("Open in Apple Health", systemImage: "heart.text.square")
                                .labelStyle(.iconOnly)
                        }
                        .help("Open in Apple Health")
                    }

                    Button {
                        isShowingRecordedLocations = true
                    } label: {
                        Label("Recorded locations", systemImage: "list.bullet.rectangle")
                    }
                    moveShareButton

                    Button {
                        setManualRouteEditing(!isEditingManualRoute)
                    } label: {
                        Label(isEditingManualRoute ? "Stop editing route" : "Edit route", systemImage: isEditingManualRoute ? "hand.draw.fill" : "hand.draw")
                    }
                    .disabled(routeCoordinates.count < 2 || isSavingManualRoute)
                    .help(isEditingManualRoute ? "Stop editing route" : "Edit route")

                    Button(role: .destructive) {
                        isConfirmingDeletion = true
                    } label: {
                        Label("Delete move", systemImage: "trash")
                    }
                    .disabled(isDeleting)
            }
        }
        .confirmationDialog(
            "Delete Move?",
            isPresented: $isConfirmingDeletion,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteMove()
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes this move from the timeline. You can undo the deletion afterwards.")
        }
        .alert("Could Not Delete Move", isPresented: $isShowingDeleteError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteErrorMessage)
        }
        .sheet(isPresented: $isShowingRecordedLocations) {
            NavigationStack {
                RecordedLocationsView(moveID: segment.id, timeZone: segment.placeTimeZone)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { isShowingRecordedLocations = false }
                        }
                    }
            }
        }
        .alert("Could Not Open Apple Health", isPresented: $isShowingHealthOpenError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Apple Health could not be opened from this device.")
        }
        // Popping never waits on route work: it is cancelled and checks before each write.
        .onDisappear {
            routeWorkTask?.cancel()
            liveManualRouteMatchTask?.cancel()
        }
        .task(id: routeRefreshKey) {
            refreshMoveGPXShareFile()
            #if DEBUG
            if ProcessInfo.processInfo.environment["MOVES_OPEN_RECORDED_LOCATIONS"] == "1" {
                isShowingRecordedLocations = true
            }
            #endif
            await refreshRouteCoordinates()
        }
    }

    private var moveMap: some View {
        MapReader { proxy in
            Map(position: $camera, interactionModes: mapInteractionModes) {
                if let start = segment.startPlace?.coordinate {
                    if showsBigMarkers {
                        Marker("Start", coordinate: start)
                            .tint(MovesPalette.place)
                    } else {
                        Annotation("Start", coordinate: start, anchor: .center) {
                            MapLocationDot(tint: MovesPalette.place)
                        }
                    }
                }

                if activeRenderedRoute.shadowCoordinates.count > 1 {
                    ForEach(Array(RouteCoordinateOps.mapPolylineSegments(activeRenderedRoute.shadowCoordinates).enumerated()), id: \.offset) { _, coordinates in
                        MapPolyline(coordinates: coordinates)
                            .stroke(activeRenderedRoute.shadowTint, lineWidth: activeRenderedRoute.shadowLineWidth)
                    }
                }

                ForEach(rawFixDotItems) { item in
                    Annotation("", coordinate: item.coordinate, anchor: .center) {
                        Circle()
                            .fill(Color.primary.opacity(0.28))
                            .frame(width: 5, height: 5)
                            .allowsHitTesting(false)
                    }
                }

                if activeRenderedRoute.coordinates.count > 1 {
                    // A trip in parts draws a line per part; the part shown sits on top.
                    ForEach(drawnLines.sorted { emphasis(of: $0) < emphasis(of: $1) }, id: \.id) { line in
                        ForEach(Array(RouteCoordinateOps.mapPolylineSegments(line.coordinates).enumerated()), id: \.offset) { _, coordinates in
                            MapPolyline(coordinates: coordinates)
                                .stroke(
                                    line.strokeGradient(shadeBySpeed: shadeRoutesBySpeed, emphasis: emphasis(of: line)),
                                    style: RouteStrokeStyle.make(for: line)
                                )
                        }
                    }
                    if let overlayTint = activeRenderedRoute.recordedOverlayTint {
                        ForEach(Array(RouteCoordinateOps.mapPolylineSegments(activeRenderedRoute.coordinates).enumerated()), id: \.offset) { _, coordinates in
                            MapPolyline(coordinates: coordinates)
                                .stroke(
                                    overlayTint,
                                    style: RouteStrokeStyle.make(
                                        for: activeRenderedRoute,
                                        lineWidth: activeRenderedRoute.overlayLineWidth
                                    )
                                )
                        }
                    }
                }

                if let end = segment.endPlace?.coordinate {
                    if showsBigMarkers {
                        Marker("End", coordinate: end)
                            .tint(.red)
                    } else {
                        Annotation("End", coordinate: end, anchor: .center) {
                            MapLocationDot(tint: .red)
                        }
                    }
                }

                if isEditingManualRoute {
                    ForEach(Array(manualRouteWaypointCoordinates.enumerated()), id: \.offset) { index, coordinate in
                        Annotation("Waypoint", coordinate: coordinate, anchor: .center) {
                            ManualRouteWaypointMarker(isActive: index == activeManualRouteWaypointIndex)
                        }
                    }
                }

                // Where the person is now; the camera still frames only this trip. Not while
                // away: a map that shows the blue dot keeps asking for the live position.
                if scenePhase != .background { UserAnnotation() }
            }
            .simultaneousGesture(manualRouteEditGesture(proxy: proxy))
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
    }

    private var moveControls: some View {
        VStack(alignment: .leading, spacing: 6) {
                if segment.modeParts.count >= 2 {
                    partPicker
                }
                if let focus, let part = focusedTripPart {
                    Text(TripPartPresentation.title(of: focus, in: segment, parts: segment.modeParts))
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    Text(part.mode.title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                } else {
                    Text(moveRouteTitle)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    // "Automotive, then Walking" for a trip that changed mode with no stop.
                    Text(segment.modeParts.isEmpty
                         ? segment.transportMode.title
                         : segment.modeParts.map(\.mode.title).joined(separator: String(localized: ", then ")))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
                if segment.usesHealthWorkoutRoute {
                    Label("Apple Health route", systemImage: "heart.fill")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(MovesPalette.healthRoute)
                }
                if segment.hasManualRouteCoordinates {
                    HStack(spacing: 10) {
                        Label("Manual route", systemImage: "hand.draw.fill")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(activeRenderedRoute.tint)

                        Button {
                            revertManualRoute()
                        } label: {
                            Label("Revert", systemImage: "arrow.uturn.backward")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(isSavingManualRoute)
                    }
                } else if isEditingManualRoute {
                    Label("Drag the route line to adjust it", systemImage: "hand.draw")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(activeRenderedRoute.tint)
                }
                if let part = focusedTripPart {
                    Text(TripPartPresentation.details(of: part))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.primary.opacity(0.75))
                    if let tertiary = TripPartPresentation.tertiary(of: part) {
                        Text(tertiary)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("\(DurationFormatter.text(for: segment.timelineDuration))   \(Measurement(value: max(routeDistance(for: routeCoordinates), 0), unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)))")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.primary.opacity(0.75))
                }

                pathPolicyControls

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Remarks", text: $draftComment, axis: .vertical)
                        .textInputAutocapitalization(.sentences)
                        .lineLimit(1...4)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(MovesPalette.textFieldBackground.opacity(0.92))
                        )
                        .accessibilityLabel("Move remarks")

                    Button("Save") {
                        saveComment()
                    }
                    .buttonStyle(.bordered)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface()
    }

    /// Whole trip, or one of its parts: the map, title, numbers, and mode button follow.
    private var partPicker: some View {
        Picker(String(localized: "Part"), selection: Binding(
            get: { focus ?? -1 },
            set: { newValue in
                focusedPart = newValue >= 0 ? newValue : nil
                frameFocus()
            }
        )) {
            Text(String(localized: "Whole trip")).tag(-1)
            ForEach(Array(segment.modeParts.enumerated()), id: \.offset) { index, part in
                Text(part.mode.title).tag(index)
            }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var moveShareButton: some View {
        if let exportFile = moveGPXShareFile {
            ShareLink(
                item: exportFile,
                subject: Text(moveRouteTitle),
                message: Text("GPX route exported from Moves."),
                preview: SharePreview(exportFile.filename)
            ) {
                Label("Share GPX", systemImage: "square.and.arrow.up")
                    .labelStyle(.iconOnly)
            }
            .disabled(isSavingManualRoute || manualRouteDrag != nil)
            .help("Share move as GPX")
            .accessibilityLabel("Share move as GPX")
        } else {
            Button {} label: {
                Label("Share GPX", systemImage: "square.and.arrow.up")
                    .labelStyle(.iconOnly)
            }
            .disabled(true)
            .help("A route is needed to share this move as GPX")
            .accessibilityLabel("Share move as GPX")
        }
    }

    private var displayedPathPolicy: RouteMatchPolicy {
        if segment.hasManualRouteCoordinates {
            return .manual
        }
        return segment.routeMatchPolicy == .manual ? .auto : segment.routeMatchPolicy
    }

    private var pathPolicyBinding: Binding<RouteMatchPolicy> {
        Binding(
            get: { displayedPathPolicy },
            set: { applyPathPolicy($0) }
        )
    }

    @ViewBuilder
    private var pathPolicyControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Path")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)

            Picker("Path", selection: pathPolicyBinding) {
                Text("Auto").tag(RouteMatchPolicy.auto)
                Text("Recorded").tag(RouteMatchPolicy.recorded)
                Text("Roads").tag(RouteMatchPolicy.roads)
                if displayedPathPolicy == .manual {
                    Text("Manual").tag(RouteMatchPolicy.manual)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .disabled(isSavingManualRoute)

            if isWaitingForDirections {
                Label("Finding the route…", systemImage: "hourglass")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
            } else if let summary = segment.routeMatchSummary, !summary.isEmpty {
                Label(summary, systemImage: pathConfidenceSymbolName)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var pathConfidenceSymbolName: String {
        switch segment.routeMatchConfidence {
        case .recorded:
            return "recordingtape"
        case .high:
            return "checkmark.circle"
        case .medium:
            return "circle.lefthalf.filled"
        case .estimated:
            return "line.diagonal"
        case .unknown:
            return "questionmark.circle"
        }
    }

    private var rawFixDotItems: [RawFixDotItem] {
        let coordinates = MoveRouteGeometry.rawCoordinates(for: segment)
        let sampled = coordinates.count > 250
            ? RouteCoordinateOps.sampleAnchors(from: coordinates, maximumCount: 250)
            : coordinates
        return sampled.enumerated().map { index, coordinate in
            RawFixDotItem(id: "\(segment.id.uuidString)-raw-\(index)", coordinate: coordinate)
        }
    }

    private func applyPathPolicy(_ policy: RouteMatchPolicy) {
        guard policy != displayedPathPolicy else { return }
        if policy == .manual {
            return
        }

        do {
            try SwiftDataTimelineRepository(modelContext: modelContext)
                .setRouteMatchPolicy(policy, for: segment)
            startRouteWork { await refreshRouteCoordinates() }
        } catch {
            print("Failed to change path: \(error.localizedDescription)")
        }
    }

    private static func makeGPXShareFile(
        for segment: MoveSegment,
        coordinates: [CLLocationCoordinate2D],
        privacyZones: [PrivacyZone] = []
    ) -> GPXShareFile? {
        // Named by when the trip began on the clock where it did, as the Timeline shows it.
        let timestamp = Self.exportFilenameTimestamp(segment.timelineStartDate, in: segment.placeTimeZone)
        guard let payload = TimelineExporter.makeMoveGPXPayload(
            move: segment,
            coordinates: coordinates,
            fileStem: "moves-\(timestamp)-\(segment.transportMode.rawValue)",
            privacyZones: privacyZones
        ) else {
            return nil
        }

        return GPXShareFile(data: payload.data, filename: payload.filename)
    }

    private func refreshMoveGPXShareFile() {
        moveGPXShareFile = Self.makeGPXShareFile(
            for: segment,
            coordinates: routeCoordinates,
            privacyZones: PrivacyZoneResolver.exportZones(
                from: PrivacyZoneResolver.loadPlaces(from: modelContext)
            )
        )
    }

    private func openAppleHealth() {
        guard let url = URL(string: "x-apple-health://") else { return }
        openURL(url) { accepted in
            if !accepted {
                isShowingHealthOpenError = true
            }
        }
    }

    private var moveRouteTitle: String {
        segment.timelineTitle
    }

    private var mapInteractionModes: MapInteractionModes {
        isEditingManualRoute && manualRouteDrag != nil ? [.zoom] : [.pan, .zoom]
    }

    private func saveComment() {
        let trimmed = draftComment.trimmingCharacters(in: .whitespacesAndNewlines)
        segment.comment = trimmed.isEmpty ? nil : trimmed

        do {
            try modelContext.save()
            refreshMoveGPXShareFile()
        } catch {
            modelContext.rollback()
            draftComment = segment.comment ?? ""
            print("Failed to save move remarks: \(error.localizedDescription)")
        }
    }

    private func manualRouteEditGesture(proxy: MapProxy) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                updateManualRouteDrag(at: value.location, proxy: proxy)
            }
            .onEnded { value in
                finishManualRouteDrag(at: value.location, proxy: proxy)
            }
    }

    private func setManualRouteEditing(_ isEditing: Bool) {
        isEditingManualRoute = isEditing
        manualRouteDrag = nil
        isIgnoringCurrentManualRouteGesture = false
        activeManualRouteWaypointIndex = nil
        liveManualRouteMatchTask?.cancel()
        liveManualRouteMatchTask = nil

        manualRouteWaypointCoordinates = isEditing
            ? ManualRouteGeometry.waypoints(for: routeCoordinates, transportMode: segment.transportMode)
            : []
    }

    private var transportModePickerContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Transport mode")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 12)

            ForEach(DayTransportBucket.allCases, id: \.self) { bucket in
                Button {
                    if let focus, let actions {
                        // The part shown changes alone; like modes join, and the trip's
                        // mode follows the part that covered the most ground.
                        if bucket.transportMode != displayedMode {
                            actions.setTransportMode(bucket.transportMode, forPart: focus, of: segment)
                        }
                    } else {
                        updateTransportBucket(to: bucket)
                    }
                    isShowingTransportPicker = false
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: bucket.symbolName)
                            .foregroundStyle(bucket.tint)
                            .frame(width: 20)

                        Text(bucket.title)
                            .foregroundStyle(.primary)

                        Spacer()

                        if displayedMode == bucket.transportMode {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(bucket.tint)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 12)
        .frame(minWidth: 220)
        .presentationCompactAdaptation(.popover)
    }

    private func updateTransportBucket(to newBucket: DayTransportBucket) {
        let newMode = newBucket.transportMode
        guard segment.transportMode != newMode else { return }

        let previousMode = segment.transportMode
        let previousModeSource = segment.transportModeSource
        let previousReviewState = segment.reviewState
        let previousRouteCacheSignature = segment.routeCacheSignature
        let previousRouteCacheCoordinatesData = segment.routeCacheCoordinatesData
        let previousManualRouteCoordinatesData = segment.manualRouteCoordinatesData
        let previousModePartsData = segment.modePartsData
        segment.transportMode = newMode
        // Marks this as the person's choice so background repair leaves it alone.
        segment.transportModeSource = .user
        segment.reviewState = .confirmed
        segment.clearCachedRouteCoordinates()
        segment.clearManualRouteCoordinates()
        routeCoordinates = MoveRouteGeometry.rawCoordinates(for: segment)
        // A trip with no fixes between its ends has no path to measure; keep what it recorded.
        if routeCoordinates.count > 1, routeDistance(for: routeCoordinates) > 0 {
            segment.distanceMeters = routeDistance(for: routeCoordinates)
        }
        refreshMoveGPXShareFile()
        manualRouteWaypointCoordinates = isEditingManualRoute
            ? ManualRouteGeometry.waypoints(for: routeCoordinates, transportMode: newMode)
            : []

        do {
            try modelContext.save()
            startRouteWork { await refreshRouteCoordinates() }
        } catch {
            segment.transportMode = previousMode
            segment.modePartsData = previousModePartsData
            segment.transportModeSource = previousModeSource
            segment.reviewState = previousReviewState
            segment.routeCacheSignature = previousRouteCacheSignature
            segment.routeCacheCoordinatesData = previousRouteCacheCoordinatesData
            segment.manualRouteCoordinatesData = previousManualRouteCoordinatesData
            routeCoordinates = segment.manualRouteCoordinates ?? MoveRouteGeometry.rawCoordinates(for: segment)
            refreshMoveGPXShareFile()
            print("Failed to save move transport mode: \(error.localizedDescription)")
        }
    }

    /// The trip as it is in the store now, or nil once it is gone. Looked up again after
    /// every await, so work that outlives a delete or a pop never touches a dead row.
    private func liveSegment(_ id: UUID) -> MoveSegment? {
        // A trip the rebuild retired meanwhile counts as gone.
        var descriptor = FetchDescriptor<MoveSegment>(predicate: #Predicate { $0.id == id && $0.dayTimeline != nil })
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    /// Route work started from a button. Cancelled when the screen goes away.
    private func startRouteWork(_ work: @escaping @MainActor () async -> Void) {
        routeWorkTask?.cancel()
        routeWorkTask = Task { @MainActor in
            await work()
        }
    }

    @MainActor
    private func refreshRouteCoordinates() async {
        let id = segment.id
        var route = await RoadRouteMatcher.displayedRoute(moveID: id, in: modelContext)
        // Switching Path settings can spend the minute's directions budget. Show the fixes,
        // say the route is still coming, and finish once a request is free again.
        while route.isWaitingForDirections, !Task.isCancelled {
            guard liveSegment(id) != nil else { return }
            routeCoordinates = route.coordinates
            guard let wait = await DirectionsRequestLimiter.shared.secondsUntilFreeSlot() else { break }
            isWaitingForDirections = true
            try? await Task.sleep(for: .seconds(wait + 1))
            guard !Task.isCancelled else { break }
            route = await RoadRouteMatcher.displayedRoute(moveID: id, in: modelContext)
        }
        isWaitingForDirections = false
        let matched = route.coordinates
        guard !Task.isCancelled, let current = liveSegment(id) else { return }
        routeCoordinates = matched
        _ = await SpeedProfileBuilder.buildAndCache(for: current, coordinates: matched)
        guard !Task.isCancelled, let latest = liveSegment(id) else { return }
        refreshMoveGPXShareFile()
        if isEditingManualRoute, manualRouteDrag == nil {
            manualRouteWaypointCoordinates = ManualRouteGeometry.waypoints(
                for: routeCoordinates,
                transportMode: latest.transportMode
            )
        }
        if modelContext.hasChanges {
            do {
                try modelContext.save()
            } catch {
                print("Failed to persist matched route cache: \(error.localizedDescription)")
            }
        }
    }

    private func updateManualRouteDrag(at point: CGPoint, proxy: MapProxy) {
        guard isEditingManualRoute, routeCoordinates.count > 1 else { return }
        guard !isIgnoringCurrentManualRouteGesture else { return }

        if manualRouteDrag == nil {
            guard let nearest = nearestRoutePoint(to: point, proxy: proxy),
                  nearest.distance <= 32 else {
                isIgnoringCurrentManualRouteGesture = true
                return
            }
            routeBeforeManualDrag = routeCoordinates
            manualRouteDrag = ManualRouteDragState(closestRouteIndex: nearest.index)
        }

        guard let draggedCoordinate = proxy.convert(point, from: .local),
              let drag = manualRouteDrag else {
            return
        }

        let anchors = ManualRouteGeometry.editAnchors(
            currentRoute: routeBeforeManualDrag,
            draggedCoordinate: draggedCoordinate,
            transportMode: segment.transportMode,
            closestIndex: drag.closestRouteIndex
        )
        manualRouteWaypointCoordinates = anchors
        activeManualRouteWaypointIndex = nearestCoordinateIndex(to: draggedCoordinate, in: anchors)
        routeCoordinates = ManualRouteGeometry.previewAnchors(
            currentRoute: routeBeforeManualDrag,
            draggedCoordinate: draggedCoordinate,
            transportMode: segment.transportMode,
            closestIndex: drag.closestRouteIndex
        )
        scheduleLiveManualRouteMatch(
            baseRoute: routeBeforeManualDrag,
            draggedCoordinate: draggedCoordinate,
            drag: drag
        )
    }

    private func finishManualRouteDrag(at point: CGPoint, proxy: MapProxy) {
        guard let drag = manualRouteDrag,
              let draggedCoordinate = proxy.convert(point, from: .local) else {
            if !routeBeforeManualDrag.isEmpty {
                routeCoordinates = routeBeforeManualDrag
            }
            manualRouteDrag = nil
            routeBeforeManualDrag = []
            activeManualRouteWaypointIndex = nil
            isIgnoringCurrentManualRouteGesture = false
            liveManualRouteMatchTask?.cancel()
            liveManualRouteMatchTask = nil
            return
        }

        let baseRoute = routeBeforeManualDrag
        manualRouteDrag = nil
        routeBeforeManualDrag = []
        activeManualRouteWaypointIndex = nil
        isIgnoringCurrentManualRouteGesture = false
        manualRouteDragRevision += 1
        liveManualRouteMatchTask?.cancel()
        liveManualRouteMatchTask = nil
        isSavingManualRoute = true

        let segmentID = segment.id
        let transportMode = segment.transportMode
        Task { @MainActor in
            let committed = await ManualRouteGeometry.committedCoordinates(
                currentRoute: baseRoute,
                draggedCoordinate: draggedCoordinate,
                transportMode: transportMode,
                closestIndex: drag.closestRouteIndex
            )

            // The trip can be deleted while the path is matched.
            guard committed.count > 1, let segment = liveSegment(segmentID) else {
                isSavingManualRoute = false
                return
            }

            segment.storeManualRouteCoordinates(committed)
            segment.routeMatchPolicy = .manual
            segment.routeMatchSummary = RouteMatchSummaries.manual
            segment.routeMatchConfidence = .unknown
            routeCoordinates = committed
            segment.distanceMeters = routeDistance(for: committed)
            refreshMoveGPXShareFile()
            if isEditingManualRoute {
                manualRouteWaypointCoordinates = ManualRouteGeometry.waypoints(
                    for: committed,
                    transportMode: segment.transportMode
                )
            }

            do {
                try modelContext.save()
            } catch {
                modelContext.rollback()
                routeCoordinates = segment.manualRouteCoordinates ?? baseRoute
                refreshMoveGPXShareFile()
                print("Failed to save manual route: \(error.localizedDescription)")
            }

            isSavingManualRoute = false
        }
    }

    private func scheduleLiveManualRouteMatch(
        baseRoute: [CLLocationCoordinate2D],
        draggedCoordinate: CLLocationCoordinate2D,
        drag: ManualRouteDragState
    ) {
        guard segment.transportMode != .boat else { return }

        manualRouteDragRevision += 1
        let revision = manualRouteDragRevision
        let transportMode = segment.transportMode

        liveManualRouteMatchTask?.cancel()
        liveManualRouteMatchTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(180))
            } catch {
                return
            }

            let matched = await ManualRouteGeometry.committedCoordinates(
                currentRoute: baseRoute,
                draggedCoordinate: draggedCoordinate,
                transportMode: transportMode,
                closestIndex: drag.closestRouteIndex
            )

            guard !Task.isCancelled,
                  revision == manualRouteDragRevision,
                  manualRouteDrag != nil,
                  matched.count > 1 else {
                return
            }

            routeCoordinates = matched
        }
    }

    private func nearestCoordinateIndex(
        to coordinate: CLLocationCoordinate2D,
        in coordinates: [CLLocationCoordinate2D]
    ) -> Int? {
        coordinates.enumerated().min { lhs, rhs in
            RouteCoordinateOps.distanceMeters(from: lhs.element, to: coordinate)
                < RouteCoordinateOps.distanceMeters(from: rhs.element, to: coordinate)
        }?.offset
    }

    private func nearestRoutePoint(to point: CGPoint, proxy: MapProxy) -> (index: Int, distance: CGFloat)? {
        var nearest: (index: Int, distance: CGFloat)?

        for (index, coordinate) in routeCoordinates.enumerated() {
            guard let routePoint = proxy.convert(coordinate, to: .local) else { continue }
            let distance = hypot(routePoint.x - point.x, routePoint.y - point.y)
            if nearest == nil || distance < nearest!.distance {
                nearest = (index, distance)
            }
        }

        return nearest
    }

    private func revertManualRoute() {
        guard segment.hasManualRouteCoordinates else { return }
        isSavingManualRoute = true

        do {
            try SwiftDataTimelineRepository(modelContext: modelContext)
                .setRouteMatchPolicy(.auto, for: segment)
            let id = segment.id
            startRouteWork {
                await refreshRouteCoordinates()
                if isEditingManualRoute, let live = liveSegment(id) {
                    manualRouteWaypointCoordinates = ManualRouteGeometry.waypoints(
                        for: routeCoordinates,
                        transportMode: live.transportMode
                    )
                }
                isSavingManualRoute = false
            }
        } catch {
            modelContext.rollback()
            routeCoordinates = segment.manualRouteCoordinates ?? routeCoordinates
            isSavingManualRoute = false
            print("Failed to revert manual route: \(error.localizedDescription)")
        }
    }

    private func deleteMove() {
        guard !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }

        let undoPayload = TimelineDeletedMovePayload(segment: segment)
        let undoManager = undoController.manager
        // Undo restores from the payload; SwiftData's own undo of a delete can crash.
        let contextUndoManager = modelContext.undoManager
        modelContext.undoManager = nil
        defer { modelContext.undoManager = contextUndoManager }

        SwiftDataTimelineRepository(modelContext: modelContext).recordRemoval(of: segment)
        modelContext.delete(segment)
        do {
            try modelContext.save()
            undoManager.registerUndo(withTarget: modelContext) { context in
                context.restoreWithoutUndo(undoPayload)
            }
            undoManager.setActionName("Delete Move")
            dismiss()
        } catch {
            modelContext.rollback()
            deleteErrorMessage = error.localizedDescription
            isShowingDeleteError = true
        }
    }
}

private struct ManualRouteDragState {
    let closestRouteIndex: Int
}

private struct RawFixDotItem: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
}

private struct ManualRouteWaypointMarker: View {
    let isActive: Bool

    var body: some View {
        Circle()
            .fill(isActive ? Color.accentColor : Color(uiColor: .systemBackground))
            .frame(width: isActive ? 14 : 10, height: isActive ? 14 : 10)
            .overlay {
                Circle()
                    .stroke(Color.accentColor, lineWidth: isActive ? 3 : 2)
            }
            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
    }
}

private extension View {
    /// Insets a map overlay card and lifts it when TabView's bottom safe area
    /// is missing (full-bleed Map) so Path / remarks stay above the tab pill.
    func detailMapOverlayChrome(bottomInset: CGFloat) -> some View {
        let tabBarLift = max(0, MovesChromeMetrics.detailOverlayTabBarClearance - bottomInset)
        return padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 8 + tabBarLift)
    }
}

/// Immutable inspection values: never retain a sample another context can delete.
struct RecordedLocationFix: Identifiable, Sendable {
    let id: String
    let timestamp: Date
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    let speed: Double
    let source: String
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    init(_ sample: LocationSample) {
        id = sample.dedupeKey; timestamp = sample.timestamp
        latitude = sample.latitude; longitude = sample.longitude
        accuracy = sample.horizontalAccuracy; speed = sample.speed
        source = sample.sourceRawValue
    }
    var sourceTitle: String {
        switch LocationSampleSource(rawValue: source) {
        case .visit: String(localized: "Visit")
        case .significantChange: String(localized: "Location change")
        case .routeTracking: String(localized: "iPhone route")
        case .watchRouteTracking: String(localized: "Watch route")
        case .fileRouteImport: String(localized: "Imported file")
        case .watchSignificantChange: String(localized: "Watch location")
        case .healthWorkoutRoute: String(localized: "Health workout")
        case .launchBackfill: String(localized: "App launch")
        case .authorizationGrant: String(localized: "Location permission")
        case .lastMile: String(localized: "Arrival or departure")
        case .continuous: String(localized: "iPhone, automatic")
        case .photoLibrary, .cameraPhoto: String(localized: "Photo")
        case .googleTimelineImport: String(localized: "Google Timeline")
        case .arcImport: String(localized: "Arc import")
        case nil: String(localized: "Other source")
        }
    }
}

/// Read-only, paginated original fixes, separate from matched or manually drawn paths.
struct RecordedLocationsView: View {
    let moveID: UUID
    /// The trip's own clock, for each fix's time.
    var timeZone: TimeZone = .current
    @Environment(\.modelContext) private var context
    @State private var fixes: [RecordedLocationFix] = []
    @State private var offset = 0
    @State private var hasNext = false
    @State private var selected: String?
    @State private var camera: MapCameraPosition = .automatic
    @State private var error: String?
    private let pageSize = 200

    private func fixClock(_ style: Date.FormatStyle) -> Date.FormatStyle {
        var style = style
        style.timeZone = timeZone
        return style
    }

    private var fixesMap: some View {
            Map(position: $camera, selection: $selected) {
                ForEach(fixes) { fix in
                    Marker(fix.timestamp.formatted(fixClock(.dateTime.hour().minute().second())), coordinate: fix.coordinate).tag(fix.id)
                }
            }
    }
    private var fixesList: some View {
            List {
                if let error { Text(error).foregroundStyle(.secondary) }
                if fixes.isEmpty, error == nil { Text("No recorded locations for this move.").foregroundStyle(.secondary) }
                ForEach(fixes) { fix in
                    Button {
                        selected = fix.id
                        camera = .region(MKCoordinateRegion(center: fix.coordinate, span: .init(latitudeDelta: 0.003, longitudeDelta: 0.003)))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(fix.timestamp, format: fixClock(.dateTime.hour().minute().second()))
                                Spacer()
                                Text(fix.sourceTitle).foregroundStyle(.secondary)
                            }
                            Text(String(format: "%.6f, %.6f", fix.latitude, fix.longitude)).font(.caption.monospacedDigit())
                            HStack {
                                if fix.accuracy >= 0 {
                                    Text("Accuracy: \(Measurement(value: fix.accuracy, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated)))")
                                }
                                if fix.speed >= 0 {
                                    Text(Measurement(value: fix.speed, unit: UnitSpeed.metersPerSecond).formatted(.measurement(width: .abbreviated)))
                                }
                            }.font(.caption).foregroundStyle(.secondary)
                        }.foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(fix.id == selected ? MovesPalette.routeTracking.opacity(0.12) : Color.clear)
                }
                HStack {
                    Button("Previous") { offset = max(0, offset - pageSize) }.disabled(offset == 0)
                    Spacer()
                    Button("Next") { offset += pageSize }.disabled(!hasNext)
                }
            }
    }
    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > 600 && geometry.size.width > geometry.size.height
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                fixesMap.frame(width: wide ? geometry.size.width * 0.48 : nil,
                               height: wide ? nil : min(240, geometry.size.height * 0.35))
                fixesList
            }
        }
        .navigationTitle("Recorded locations")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: offset) {
            let container = context.container
            let id = moveID
            let pageOffset = offset
            do {
                let page = try await importWorkerValue(Task.detached(priority: .userInitiated) {
                    let reader = ModelContext(container)
                    var query = FetchDescriptor<LocationSample>(predicate: #Predicate { $0.moveSegment?.id == id }, sortBy: [SortDescriptor(\.timestamp), SortDescriptor(\.dedupeKey)])
                    query.fetchLimit = 201; query.fetchOffset = pageOffset
                    return try reader.fetch(query).map(RecordedLocationFix.init)
                })
                try Task.checkCancellation()
                fixes = Array(page.prefix(pageSize)); hasNext = page.count > pageSize; error = nil
                selected = nil; camera = .automatic
            } catch is CancellationError { }
            catch { self.error = String(localized: "Locations couldn’t be loaded.") }
        }
    }
}
