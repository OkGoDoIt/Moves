import Combine
import CoreData
import MapKit
import SwiftData
import SwiftUI

/// Browsable map for any range: range pill, routes/heat/fog, mode chips, and a time scrubber.
struct MapTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var controller: MovesRootController
    /// How many days the store holds, so a new day reloads the range. A count, not a
    /// `@Query` of every day refetched on the main context with each save.
    @State private var dayCount = 0
    /// Where All Time starts.
    @State private var firstRecordedDate: Date?
    @AppStorage(MapRouteShadingSettings.shadeRoutesBySpeedKey) private var shadeRoutesBySpeed = true

    @State private var selection = MapRangeSelection.allTime()
    @State private var loader = MapWindowLoader()
    @State private var coverage = MapCoverageController()
    @State private var layer: MapCoverageLayer = MapTabView.initialLayer()
    @State private var enabledModes: Set<TransportMode> = []
    @State private var camera: MapCameraPosition = .region(MapCameraDefaults.launchRegion)
    /// The camera once it settles. Nothing in `body` reads the camera while it moves.
    @State private var visibleRegion = MapCameraDefaults.launchRegion
    /// The camera as it moves, read only by the bitmap overlay.
    @State private var cameraState = MapCameraState()
    /// The trip picked on the Routes bitmap, found through the activity index.
    @State private var selectedTrack: MapActivityTrack?
    /// The camera once it settles, which is when Heat and Fog redraw.
    @State private var restingCameraRect: MercatorRect?
    @State private var mapSize: CGSize = .zero
    /// The map's height as a share of the screen. Zoomed all the way out, the flat map shows about
    /// a quarter of the world's width on a phone, and never more than half however it is shaped;
    /// a shorter map shows more of the width. Pinching out past the limit shrinks it, down to a
    /// square that holds half the world, and zooming back in restores it.
    @State private var mapHeightScale: CGFloat = 1
    @State private var worldPinch: WorldPinch?
    @State private var shrunkWidestSpan: Double = 0
    /// Where the top bar ends and the chips begin, so a shrunken map sits between them.
    @State private var screenSize: CGSize = .zero
    @State private var topBarBottom: CGFloat = 0
    @State private var chipsTop: CGFloat = 0
    @State private var userLocation: CLLocationCoordinate2D?
    /// All Time opens on where you are rather than fitting years of travel, once per visit to it.
    @State private var hasFramedAllTime = false
    @State private var selectedRouteID: UUID?
    @State private var isShowingRangeSheet = false
    @State private var isShowingShare = false
    @State private var isShowingSaveTrip = false
    @State private var isShowingTrips = false
    @State private var presentedTripID: UUID?
    @State private var knownModes: Set<TransportMode> = []
    @State private var coverageRevision = 0

    private var calendar: Calendar { .autoupdatingCurrent }
    /// Store changes that Heat and Fog redraw for. One shared publisher: one built in `body`
    /// would be replaced, and its debounce restarted, on every camera frame.
    private static let coverageChanges: AnyPublisher<Notification, Never> =
        Publishers.Merge3(NotificationCenter.default.publisher(for: .movesLocationSamplesDidChange),
                          NotificationCenter.default.publisher(for: ModelContext.didSave),
                          NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange))
            .filter(MapTabView.changesWhatTheMapDraws)
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .share()
            .eraseToAnyPublisher()

    /// Entities the activity index is built from.
    nonisolated static let drawnEntityNames: Set<String> = ["MoveSegment", "VisitPlace", "LocationSample"]

    /// Whether a save or remote change touches trips, stays, or fixes. Other saves (share-card
    /// caches, visited cells, settings) would otherwise rebuild the index every few seconds.
    nonisolated static func changesWhatTheMapDraws(_ notification: Notification) -> Bool {
        if notification.name == ModelContext.didSave {
            guard let info = notification.userInfo else { return true }
            let keys = [
                ModelContext.NotificationKey.insertedIdentifiers.rawValue,
                ModelContext.NotificationKey.updatedIdentifiers.rawValue,
                ModelContext.NotificationKey.deletedIdentifiers.rawValue
            ]
            var sawIdentifiers = false
            for key in keys {
                guard let identifiers = info[key] as? [PersistentIdentifier] else { continue }
                sawIdentifiers = true
                if identifiers.contains(where: { drawnEntityNames.contains($0.entityName) }) {
                    #if DEBUG
                    let names = Dictionary(grouping: identifiers, by: \.entityName).mapValues(\.count)
                    MapPerformanceProbe.log.notice("store change \(key, privacy: .public): \(names.description, privacy: .public)")
                    #endif
                    return true
                }
            }
            return !sawIdentifiers
        }
        if notification.name == .NSPersistentStoreRemoteChange,
           let url = notification.userInfo?[NSPersistentStoreURLKey] as? URL {
            return !url.lastPathComponent.hasPrefix("ShareMapCache")
        }
        return true
    }

    /// Reads the day count and the first day with anything on it: two small fetches.
    private func refreshDayFacts() {
        let count = (try? modelContext.fetchCount(FetchDescriptor<DayTimeline>())) ?? 0
        if count != dayCount { dayCount = count }
        var earliest = FetchDescriptor<DayTimeline>(sortBy: [SortDescriptor(\.dayStart, order: .forward)])
        earliest.fetchLimit = 60
        let days = (try? modelContext.fetch(earliest)) ?? []
        let first = (days.first(where: \.hasRecordedActivity) ?? days.first)?.dayStart
        if first != firstRecordedDate { firstRecordedDate = first }
    }

    /// Whether the range has a day to share: a count, not a fetch of the days.
    private var hasShareableDays: Bool {
        guard dayCount > 0 else { return false }
        guard selection.granularity != .allTime else { return true }
        let keys = selection.overlappingDayStarts(calendar: calendar).map { DayTimeline.makeDayKey(for: $0) }
        let descriptor = FetchDescriptor<DayTimeline>(predicate: #Predicate { keys.contains($0.dayKey) })
        return ((try? modelContext.fetchCount(descriptor)) ?? 0) > 0
    }

    /// The days the share gallery covers, read when it opens.
    private func fetchShareTimelines() -> [DayTimeline] {
        let all = FetchDescriptor<DayTimeline>(sortBy: [SortDescriptor(\.dayStart, order: .forward)])
        if selection.granularity == .allTime {
            return (try? modelContext.fetch(all)) ?? []
        }
        let keys = selection.overlappingDayStarts(calendar: calendar).map { DayTimeline.makeDayKey(for: $0) }
        let descriptor = FetchDescriptor<DayTimeline>(
            predicate: #Predicate { keys.contains($0.dayKey) },
            sortBy: [SortDescriptor(\.dayStart, order: .forward)]
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    /// Honors `MOVES_MAP_LAYER` so agents can screenshot Heat / Fog without tapping.
    private static func initialLayer() -> MapCoverageLayer {
        if let raw = ProcessInfo.processInfo.environment["MOVES_MAP_LAYER"],
           let layer = MapCoverageLayer(rawValue: raw) {
            return layer
        }
        return .routes
    }

    private var displayedRoutes: [MapDisplayedRoute] {
        loader.routes.filter { route in
            enabledModes.isEmpty || enabledModes.contains(route.transportMode)
        }
    }

    private var selectedRoute: MapDisplayedRoute? {
        if routesAsBitmap {
            return selectedTrack.map(Self.displayedRoute(from:))
        }
        return displayedRoutes.first { $0.id == selectedRouteID }
    }

    /// With hundreds of trips or stays in the range, Routes draws them into one bitmap instead of
    /// a polyline or annotation each; only the selected trip is drawn on its own.
    private var routesAsBitmap: Bool {
        layer == .routes && rangeIsLarge
    }

    /// The mode filter Heat, Fog, and the Routes bitmap draw with; nil is every mode.
    private var modeFilter: Set<TransportMode>? {
        let present = Set(loader.presentModes)
        return enabledModes.isEmpty || present.isSubset(of: enabledModes) ? nil : enabledModes
    }

    /// More trips or stays in the range than polylines and annotations can carry smoothly.
    /// Counted from the activity index only. Until it is ready the range counts as large, which
    /// is the cheap path: deciding from the loader's own output would make the two feed each other.
    private var rangeIsLarge: Bool {
        let threshold = MapCoverageRenderer.routeRasterThreshold
        _ = coverage.indexGeneration
        guard let counts = coverage.counts(interval: selection.focus, modes: modeFilter) else { return true }
        return counts.tracks > threshold || counts.stays > threshold
    }

    private static func displayedRoute(from track: MapActivityTrack) -> MapDisplayedRoute {
        let coordinates = track.chunks.enumerated().flatMap { offset, chunk in
            (offset == 0 ? chunk.points : Array(chunk.points.dropFirst())).map(\.coordinate)
        }
        return MapDisplayedRoute(
            id: track.id,
            startDate: track.start,
            endDate: track.end,
            distanceMeters: track.distanceMeters,
            rendered: RenderedRoute(
                id: track.id.uuidString,
                coordinates: coordinates,
                usesHighAccuracyRouteTracking: false,
                usesHealthWorkoutRoute: false,
                transportMode: track.mode,
                speedFractions: nil,
                confidence: .medium,
                origin: .sensor
            )
        )
    }

    var body: some View {
        let _ = MapPerformanceProbe.shared.bodyEvaluated()
        ZStack(alignment: .top) {
            GeometryReader { proxy in
                let layout = WorldMapLayout(screen: proxy.size, heightScale: mapHeightScale,
                                            topBarBottom: topBarBottom, chipsTop: chipsTop)
                map
                    // MapKit draws past its own bounds; a shrunken map keeps to its frame.
                    .clipShape(.rect(cornerRadius: 20 * layout.progress, style: .continuous))
                    .frame(width: proxy.size.width, height: layout.height)
                    .position(x: proxy.size.width / 2, y: layout.centerY)
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { screenSize = $0 }
            .background(Color(.systemGroupedBackground))
            .ignoresSafeArea()

            VStack(spacing: 0) {
                if coverage.loadFailed, layer != .routes {
                    Text(String(localized: "Coverage couldn’t be loaded."))
                        .font(.caption).padding(8).background(.regularMaterial, in: Capsule())
                }
                topBar
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { topBarBottom = $0 }

                if coverage.isCatchingUp {
                    Text(String(localized: "Catching up on your history"))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.top, 6)
                        .transition(.opacity)
                }

                Spacer(minLength: 0)

                HStack(alignment: .bottom) {
                    MapLayerChips(
                        layer: $layer,
                        enabledModes: $enabledModes,
                        presentModes: loader.presentModes
                    )
                    Spacer(minLength: 8)
                }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { chipsTop = $0 }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)

                MapTimeScrubber(buckets: filteredHistogram, selection: $selection, firstRecorded: firstRecordedDate)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }
        }
        .task(id: loadKey) {
            // Every scrubber tick changes the key. This task is cancelled by the next one,
            // so a drag only loads once it pauses.
            try? await Task.sleep(for: .milliseconds(120))
            // Nothing loads while the app is leaving or away; the key changes on return.
            guard !Task.isCancelled, scenePhase == .active else { return }
            // Know the range's size before choosing between polylines and the bitmap.
            await coverage.prepare(container: modelContext.container)
            guard !Task.isCancelled else { return }
            let started = CACurrentMediaTime()
            await loader.load(
                selection: selection,
                modelContext: modelContext,
                cameraRegion: visibleRegion,
                includeRoutes: !rangeIsLarge,
                calendar: calendar,
                summaries: MapCoverageController.usesTiles && coverage.summariesCover(selection.interval)
                    ? (coverage.summaries, coverage.indexGeneration) : nil
            )
            MapPerformanceProbe.shared.mark("routes load (\(loader.routes.count) routes, \(loader.visits.count) stays)", since: started)
            syncEnabledModes()
        }
        .onChange(of: coverageKey, initial: true) { _, _ in
            requestCoverage()
        }
        .task(id: followsUserLocation) {
            guard followsUserLocation else { return }
            await followUserLocation()
        }
        .onReceive(Self.coverageChanges) { _ in
            coverageRevision += 1
            coverage.noteRevision(coverageRevision, container: modelContext.container)
            refreshDayFacts()
        }
        .onAppear {
            coverageRevision += 1
            refreshDayFacts()
        }
        .onChange(of: loader.cameraFitKey) { _, _ in
            fitCamera()
            if layer == .routes, !routesAsBitmap, let opened = MapPerformanceProbe.shared.openedAt {
                MapPerformanceProbe.shared.mark("open to routes ready", since: opened)
                MapPerformanceProbe.shared.openedAt = nil
            }
        }
        .onChange(of: selection) { _, _ in
            MapPerformanceProbe.shared.activity("range")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                coverage.resume()
                requestCoverage()
            } else {
                // Leaving must be instant: the watchdog kills an app whose main thread stays
                // busy while its scene moves to the background, and that stops capture too.
                let started = CACurrentMediaTime()
                coverage.suspend()
                loader.suspend()
                MapPerformanceProbe.shared.mark("suspend for \(phase == .background ? "background" : "inactive")", since: started)
                MapPerformanceProbe.shared.watchMainThread("leaving the app")
            }
        }
        .onChange(of: coverage.latestActivity?.latitude) { _, _ in
            fitCamera()
        }
        .onChange(of: coverage.indexGeneration) { _, generation in
            // New months on disk: the scrubber's bars follow without reloading routes.
            guard MapCoverageController.usesTiles, coverage.summariesCover(selection.interval) else { return }
            loader.refreshHistogram(selection: selection, modelContext: modelContext, calendar: calendar,
                                    summaries: (coverage.summaries, generation))
        }
        .onChange(of: selection.granularity) { _, granularity in
            if granularity != .allTime { hasFramedAllTime = false }
        }
        .onChange(of: controller.requestedMapInterval) { _, newValue in
            applyRequestedInterval(newValue)
        }
        .onChange(of: firstRecordedDate, initial: true) { _, newValue in
            guard selection.granularity == .allTime, !selection.isCustom else { return }
            selection = .preset(.allTime, now: .now, calendar: calendar, firstRecorded: newValue)
        }
        .onAppear {
            MapPerformanceProbe.shared.openedAt = CACurrentMediaTime()
            loader.invalidateHistogram()
            applyRequestedInterval(controller.requestedMapInterval)
        }
        .task {
            await applyScreenshotLaunchFlags()
        }
        .sheet(isPresented: $isShowingRangeSheet) {
            MapRangeSheet(selection: $selection, firstRecorded: firstRecordedDate) {
                isShowingRangeSheet = false
            }
        }
        .sheet(isPresented: $isShowingShare) {
            MovesShareGalleryView(
                dayTimelines: fetchShareTimelines(),
                initialDate: selection.focus.start,
                initialPeriod: selection.sharePeriod
            )
        }
        .sheet(isPresented: $isShowingSaveTrip) {
            SaveTripSheet(interval: selection.focus) { trip in
                presentedTripID = trip.id
            }
        }
        .sheet(isPresented: $isShowingTrips) {
            NavigationStack {
                TripListView()
                    .navigationDestination(for: UUID.self) { tripID in
                        TripDetailView(tripID: tripID, onLeave: { isShowingTrips = false })
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(String(localized: "Done")) {
                                isShowingTrips = false
                            }
                        }
                    }
            }
        }
        .sheet(isPresented: Binding(
            get: { presentedTripID != nil },
            set: { if !$0 { presentedTripID = nil } }
        )) {
            if let presentedTripID {
                NavigationStack {
                    TripDetailView(tripID: presentedTripID, onLeave: { self.presentedTripID = nil })
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(String(localized: "Done")) {
                                    self.presentedTripID = nil
                                }
                            }
                        }
                }
            }
        }
    }

    private var loadKey: String {
        let zoomBucket = visibleRegion.span.latitudeDelta < MapWindowLoader.detailedZoomLatitudeDelta ? "in" : "out"
        return [
            String(selection.focus.start.timeIntervalSinceReferenceDate),
            String(selection.focus.end.timeIntervalSinceReferenceDate),
            selection.granularity.rawValue,
            zoomBucket,
            rangeIsLarge ? "large" : "small",
            scenePhase == .active ? "active" : "away",
            String(dayCount)
        ]
        .joined(separator: "|")
    }

    private var filteredHistogram: [MapHistogramBucket] {
        let hidden: Set<TransportMode> = enabledModes.isEmpty ? [] : Set(loader.presentModes).subtracting(enabledModes)
        return loader.filteredBuckets(hiding: hidden, selection: selection, calendar: calendar)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Color.clear.frame(width: 40, height: 40)

            MapRangePill(
                selection: selection,
                now: .now,
                calendar: calendar,
                onStep: { delta in
                    selectedRouteID = nil
                    selectedTrack = nil
                    selection = selection.stepped(by: delta, now: .now, calendar: calendar)
                },
                onOpenSheet: { isShowingRangeSheet = true },
                onSaveAsTrip: { isShowingSaveTrip = true },
                onOpenTrips: { isShowingTrips = true }
            )
            .frame(maxWidth: .infinity)

            Button {
                isShowingShare = true
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular, in: Circle())
            .accessibilityLabel(String(localized: "Share"))
            .disabled(!hasShareableDays)
        }
    }

    /// Everything a Heat or Fog bitmap depends on. Camera motion only counts once it settles.
    private var coverageKey: String {
        [
            layer.rawValue,
            routesAsBitmap ? "bitmap" : "-",
            String(selection.focus.start.timeIntervalSinceReferenceDate),
            String(selection.focus.end.timeIntervalSinceReferenceDate),
            enabledModes.map(\.rawValue).sorted().joined(separator: ","),
            String(coverageRevision),
            colorScheme == .dark ? "dark" : "light",
            restingCameraRect.map { "\($0.minX),\($0.minY),\($0.maxX),\($0.maxY)" } ?? "-",
            "\(mapSize.width)x\(mapSize.height)"
        ]
        .joined(separator: "|")
    }

    private func requestCoverage() {
        guard layer != .routes || routesAsBitmap, let viewport = restingCameraRect ?? cameraState.rect, mapSize.width > 1 else { return }
        let modes = modeFilter
        coverage.update(MapCoverageController.Update(
            container: modelContext.container,
            revision: coverageRevision,
            request: MapCoverageRenderRequest(
                layer: layer,
                viewport: viewport,
                viewSize: mapSize,
                isDark: colorScheme == .dark
            ),
            interval: selection.focus,
            modes: modes,
            includeUndated: selection.granularity == .allTime,
            isAllTime: selection.granularity == .allTime && !selection.isCustom && selection.focus == selection.interval
        ))
    }

    /// Whether anything on screen draws the live location: the coverage overlay, in front.
    ///
    /// The stream asks Core Location for its best accuracy, for the whole process. Left
    /// running after the app went to the background, it kept that request alive under
    /// everyday capture for as long as the Map tab had been the last one open.
    private var followsUserLocation: Bool {
        scenePhase == .active && (layer != .routes || routesAsBitmap)
    }

    /// Feeds the clearing around the location dot. Only runs while Heat or Fog is up, and never
    /// asks for permission.
    private func followUserLocation() async {
        let status = CLLocationManager().authorizationStatus
        guard status == .authorizedAlways || status == .authorizedWhenInUse else { return }
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if let location = update.location {
                    userLocation = location.coordinate
                }
            }
        } catch {}
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                if layer == .routes, !routesAsBitmap {
                    routeContent
                    visitContent
                }
                // A map that shows the blue dot keeps asking for the live position.
                if scenePhase != .background { UserAnnotation() }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted))
            .overlay {
                if layer != .routes || routesAsBitmap {
                    MapCoverageOverlay(
                        controller: coverage,
                        layer: layer,
                        cameraState: cameraState,
                        userLocation: userLocation,
                        isDark: colorScheme == .dark,
                        highlight: routesAsBitmap ? selectedTrack : nil
                    )
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { mapSize = $0 }
            .overlay(alignment: .topLeading) {
                if let selectedRoute, layer == .routes {
                    routeCallout(selectedRoute)
                        .padding(14)
                        .padding(.top, 104)
                }
            }
            .onMapCameraChange(frequency: .continuous) { context in
                let started = CACurrentMediaTime()
                MapPerformanceProbe.shared.activity("camera")
                cameraState.rect = MercatorRect(context.rect)
                cameraState.distance = context.camera.distance
                MapPerformanceProbe.shared.cameraCallback(took: CACurrentMediaTime() - started)
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                MapPerformanceProbe.shared.settledAt = CACurrentMediaTime()
                let rect = MercatorRect(context.rect)
                cameraState.rect = rect
                cameraState.distance = context.camera.distance
                restingCameraRect = rect
                visibleRegion = context.region
                // Zoomed back in some other way (a double tap, a range that frames itself): showing
                // well under the widest span it has shown while shrunk. Width, because the camera's
                // distance also changes with the map's height.
                if mapHeightScale < 1 {
                    shrunkWidestSpan = max(shrunkWidestSpan, rect.width)
                    if worldPinch == nil, rect.width < shrunkWidestSpan / 2 {
                        shrunkWidestSpan = 0
                        withAnimation(.smooth(duration: 0.3)) { mapHeightScale = 1 }
                    }
                } else {
                    shrunkWidestSpan = 0
                }
            }
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in worldPinchChanged(value.magnification) }
                    .onEnded { _ in worldPinchEnded() }
            )
            .simultaneousGesture(
                SpatialTapGesture().onEnded { event in
                    guard layer == .routes,
                          let coordinate = proxy.convert(event.location, from: .local) else { return }
                    if routesAsBitmap {
                        selectTrack(near: coordinate)
                    } else {
                        selectRoute(near: coordinate)
                    }
                }
            )
        }
    }

    /// A pinch out at MapKit's limit shrinks the map toward a square; a pinch in on a shrunken
    /// map grows it back. Anywhere else the pinch is MapKit's alone.
    private var worldLayout: WorldMapLayout {
        WorldMapLayout(screen: screenSize, heightScale: mapHeightScale, topBarBottom: topBarBottom, chipsTop: chipsTop)
    }

    private func worldPinchChanged(_ magnification: CGFloat) {
        let minimum = worldLayout.minimumScale
        guard minimum < 1 else { return }
        var pinch = worldPinch ?? WorldPinch()
        if pinch.engaged == nil {
            if mapHeightScale < 1 || pinch.noteOutward(magnification: magnification, distance: cameraState.distance) {
                pinch.engaged = WorldPinch.Start(magnification: magnification, scale: mapHeightScale)
            }
        }
        if let start = pinch.engaged {
            let scale = start.scale * magnification / max(start.magnification, 0.01)
            mapHeightScale = min(max(scale, minimum), 1)
        }
        worldPinch = pinch
    }

    /// Close to either end, the map settles there.
    private func worldPinchEnded() {
        worldPinch = nil
        let minimum = worldLayout.minimumScale
        guard mapHeightScale < 1 else { return }
        let target: CGFloat? = mapHeightScale - minimum < 0.08 ? minimum : (1 - mapHeightScale < 0.08 ? 1 : nil)
        if let target, target != mapHeightScale {
            withAnimation(.smooth(duration: 0.25)) { mapHeightScale = target }
        }
    }

    @MapContentBuilder
    private var routeContent: some MapContent {
        // The selected route can scrub out of the window. Nothing dims while it is gone.
        let visibleSelection = selectedRoute?.id
        ForEach(displayedRoutes) { item in
            let route = item.rendered
            let isSelected = item.id == visibleSelection
            let dims = visibleSelection != nil && !isSelected
            let emphasis = dims ? 0.28 : 1.0
            let width = isSelected ? route.lineWidth + 3.5 : route.lineWidth

            if route.shadowCoordinates.count > 1 {
                ForEach(Array(RouteCoordinateOps.mapPolylineSegments(route.shadowCoordinates).enumerated()), id: \.offset) { _, coordinates in
                    MapPolyline(coordinates: coordinates)
                        .stroke(route.shadowTint, lineWidth: route.shadowLineWidth)
                }
            }

            if route.coordinates.count > 1 {
                ForEach(Array(RouteCoordinateOps.mapPolylineSegments(route.coordinates).enumerated()), id: \.offset) { _, coordinates in
                    MapPolyline(coordinates: coordinates)
                        .stroke(
                            route.strokeGradient(shadeBySpeed: shadeRoutesBySpeed, emphasis: emphasis),
                            style: RouteStrokeStyle.make(for: route, lineWidth: width)
                        )
                }
                if let overlayTint = route.recordedOverlayTint {
                    ForEach(Array(RouteCoordinateOps.mapPolylineSegments(route.coordinates).enumerated()), id: \.offset) { _, coordinates in
                        MapPolyline(coordinates: coordinates)
                            .stroke(
                                MovesPalette.opaqueRouteColor(overlayTint, opacity: emphasis),
                                style: RouteStrokeStyle.make(for: route, lineWidth: max(width - 2.25, 1.25))
                            )
                    }
                }
            }
        }
    }

    @MapContentBuilder
    private var visitContent: some MapContent {
        ForEach(loader.visits) { visit in
            Annotation(visit.title, coordinate: visit.coordinate, anchor: .center) {
                MapLocationDot(tint: MovesPalette.place, isSelected: false)
                    .accessibilityLabel(visit.title)
            }
        }
    }

    private func routeCallout(_ route: MapDisplayedRoute) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: route.transportMode.symbolName)
                    .foregroundStyle(MovesPalette.transport(route.transportMode))
                VStack(alignment: .leading, spacing: 1) {
                    Text(routeStartText(route))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    Text(calloutSubtitle(route))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                openInTimeline(route.startDate)
            } label: {
                Text(String(localized: "Open in Timeline"))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(MovesPalette.border, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.1), radius: 10, y: 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(calloutSubtitle(route))
    }

    /// "Tue 4:22 PM" on the clock where the trip began, with the zone when it is not the phone's.
    private func routeStartText(_ route: MapDisplayedRoute) -> String {
        let zone = route.rendered.coordinates.first.flatMap(PlaceTimeZone.timeZone(at:)) ?? .autoupdatingCurrent
        return MovesStatisticsFormatting.withZone(
            PlaceClock.format(route.startDate, .dateTime.weekday(.abbreviated).hour().minute(), in: zone),
            zone,
            at: route.startDate
        )
    }

    private func calloutSubtitle(_ route: MapDisplayedRoute) -> String {
        let duration = DurationFormatter.text(for: max(route.endDate.timeIntervalSince(route.startDate), 0))
        let distance = Measurement(value: max(route.distanceMeters, 0), unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
        return "\(route.transportMode.title) · \(duration) · \(distance)"
    }

    private func selectRoute(near coordinate: CLLocationCoordinate2D) {
        let threshold = max(visibleRegion.span.latitudeDelta * 111_000 * 0.025, 35)
        let tap = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        var best: (UUID, CLLocationDistance)?
        for route in displayedRoutes {
            for point in route.rendered.coordinates {
                let distance = tap.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
                if distance < threshold, distance < (best?.1 ?? .greatestFiniteMagnitude) {
                    best = (route.id, distance)
                }
            }
        }
        withAnimation(.easeInOut(duration: 0.18)) {
            selectedRouteID = best?.0
        }
    }

    /// Bitmap mode: hit-test the tap against the tiles, within about 22 points, then load that
    /// trip by id. Off the main thread.
    private func selectTrack(near coordinate: CLLocationCoordinate2D) {
        guard let rect = cameraState.rect, mapSize.width > 0 else { return }
        let mapPointsPerPoint = rect.width / Double(mapSize.width)
        let tolerance = 22 * mapPointsPerPoint
        Task {
            let found = await coverage.trip(near: MercatorPoint(coordinate), tolerance: tolerance, mapPointsPerPoint: mapPointsPerPoint)
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedTrack = found
            }
        }
    }

    private func openInTimeline(_ date: Date) {
        if let url = MapDeepLink.timelineURL(at: date) {
            openURL(url)
        } else {
            controller.selectedTab = .timeline
            controller.requestedJumpDate = date
            controller.requestedJumpMoment = date
        }
    }

    private func fitCamera() {
        if selection.granularity == .allTime, !selection.isCustom {
            // Years of travel span countries. Open at city scale on where you are, or failing
            // that where you last were, and leave the camera alone after that.
            guard !hasFramedAllTime else { return }
            let latest = loader.visits.max { $0.arrivalDate < $1.arrivalDate }?.coordinate
                ?? coverage.latestActivity
            guard let region = MapCameraDefaults.cityRegion(
                userLocation: MapCameraDefaults.currentLocation(),
                latestActivity: latest
            ) else { return }
            hasFramedAllTime = true
            camera = .region(region)
            return
        }
        if loader.routes.isEmpty, loader.visits.isEmpty, let region = coverage.region(interval: selection.focus, modes: modeFilter) {
            camera = .region(region)
            return
        }
        let coordinates = displayedRoutes.flatMap(\.rendered.coordinates) + loader.visits.map(\.coordinate)
        guard !coordinates.isEmpty else { return }
        camera = .region(MapRegionFactory.region(for: coordinates))
    }

    private func syncEnabledModes() {
        let present = Set(loader.presentModes)
        let added = present.subtracting(knownModes)
        enabledModes.subtract(enabledModes.subtracting(present))
        enabledModes.formUnion(added)
        if enabledModes.isEmpty {
            enabledModes = present
        }
        knownModes = present
    }

    private func applyRequestedInterval(_ interval: DateInterval?) {
        guard let interval else { return }
        selection = .custom(start: interval.start, end: interval.end, calendar: calendar)
        controller.requestedMapInterval = nil
    }

    /// `MOVES_OPEN_SAVE_TRIP` / `MOVES_OPEN_TRIP` wait for the demo seeder, then open the sheet or detail.
    private func applyScreenshotLaunchFlags() async {
        let env = ProcessInfo.processInfo.environment
        let wantsSave = env["MOVES_OPEN_SAVE_TRIP"] == "1"
        let wantsDetail = env["MOVES_OPEN_TRIP"] == "1"
        guard wantsSave || wantsDetail else { return }
        await waitForSeededDays()
        if wantsSave {
            isShowingSaveTrip = true
        }
        if wantsDetail {
            presentedTripID = ensureScreenshotTrip().id
        }
    }

    private func waitForSeededDays() async {
        for _ in 0..<60 {
            if ((try? modelContext.fetchCount(FetchDescriptor<VisitPlace>.live())) ?? 0) > 0 {
                refreshDayFacts()
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// Reuses an existing trip covering the current range, or saves one for screenshots.
    private func ensureScreenshotTrip() -> NamedTrip {
        TripRangeStats.ensureScreenshotTrip(
            covering: selection.focus,
            in: modelContext,
            calendar: calendar
        )
    }
}

/// Where the Map opens: city scale, centred on you if the system knows where you are,
/// otherwise on the most recent activity.
enum MapCameraDefaults {
    /// About 13 km tall: a city, not a country. `MOVES_MAP_SPAN_KM` overrides it so agents can
    /// screenshot Heat and Fog at a set zoom.
    static let citySpan: MKCoordinateSpan = {
        if let raw = ProcessInfo.processInfo.environment["MOVES_MAP_SPAN_KM"], let km = Double(raw), km > 0 {
            let degrees = min(km / 111, 170)
            return MKCoordinateSpan(latitudeDelta: degrees, longitudeDelta: degrees)
        }
        return MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
    }()

    /// Shown for the instant before data loads.
    static var launchRegion: MKCoordinateRegion {
        cityRegion(userLocation: currentLocation(), latestActivity: nil) ?? MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: -33.86, longitude: 151.21),
            span: citySpan
        )
    }

    static func cityRegion(
        userLocation: CLLocationCoordinate2D?,
        latestActivity: CLLocationCoordinate2D?
    ) -> MKCoordinateRegion? {
        let center = [userLocation, latestActivity]
            .compactMap { $0 }
            .first(where: MapRegionFactory.isUsableCoordinate)
        guard let center else { return nil }
        return MapRegionFactory.snapshotSafe(MKCoordinateRegion(center: center, span: citySpan))
    }

    /// The system's last fix, without starting updates or asking for permission.
    static func currentLocation() -> CLLocationCoordinate2D? {
        let manager = CLLocationManager()
        let status = manager.authorizationStatus
        guard status == .authorizedAlways || status == .authorizedWhenInUse,
              let location = manager.location,
              abs(location.timestamp.timeIntervalSinceNow) < 7 * 86_400 else { return nil }
        return location.coordinate
    }
}

/// Where the Map tab's map sits as it shrinks toward a square for a wider view of the world.
///
/// MapKit's flat map stops zooming out at a fixed camera distance, which fixes how much of the
/// world's height it shows; the width it shows is that height times the map's own shape, up to
/// half the world, which it never goes past. So a portrait map shows about a quarter of the
/// world's width, and a square one shows half.
struct WorldMapLayout {
    /// MapKit stops around 37,000 km up on an iPhone 18 Pro (iOS 27), nearer on smaller screens.
    /// Only a camera at least this far out can be at the limit.
    static let farDistance = 15_000_000.0

    let screen: CGSize
    let heightScale: CGFloat
    let topBarBottom: CGFloat
    let chipsTop: CGFloat

    /// Room left between the top bar and the chips.
    private var gap: CGFloat? {
        chipsTop > topBarBottom + 2 * Self.gapMargin ? chipsTop - topBarBottom - 2 * Self.gapMargin : nil
    }

    static let gapMargin: CGFloat = 8

    /// The smallest height share: a square, which already shows half the world's width, or the
    /// gap between the controls on a short screen, so the controls never cover the map's
    /// attribution. A landscape map is wider than tall already and never shrinks.
    var minimumScale: CGFloat {
        guard screen.height > 0, screen.width < screen.height else { return 1 }
        return min(screen.width, gap ?? screen.width) / screen.height
    }

    /// 0 at full height, 1 at the smallest.
    var progress: CGFloat {
        let minimum = minimumScale
        guard minimum < 1 else { return 0 }
        return min(max((1 - heightScale) / (1 - minimum), 0), 1)
    }

    var height: CGFloat {
        screen.height * max(heightScale, minimumScale)
    }

    /// Centred in the gap between the top bar and the chips as it shrinks.
    var centerY: CGFloat {
        let middle = screen.height / 2
        guard chipsTop > topBarBottom else { return middle }
        let target = min(max((topBarBottom + chipsTop) / 2, height / 2), screen.height - height / 2)
        return middle + (target - middle) * progress
    }
}

/// A pinch, and once it has started resizing the map, where it started.
struct WorldPinch {
    struct Start {
        let magnification: CGFloat
        let scale: CGFloat
    }

    var engaged: Start?
    private var last: (magnification: CGFloat, distance: Double)?
    private var stalled = 0

    /// Whether the pinch has hit MapKit's limit: still spreading outward while the camera, already
    /// far out, has stopped moving away. The limit's distance differs from phone to phone, so it
    /// is found by watching rather than by a number.
    mutating func noteOutward(magnification: CGFloat, distance: Double) -> Bool {
        defer { last = (magnification, distance) }
        guard let last, distance >= WorldMapLayout.farDistance else {
            stalled = 0
            return false
        }
        if magnification < last.magnification - 0.005 {
            stalled = distance <= last.distance * 1.002 ? stalled + 1 : 0
        }
        return stalled >= 2
    }
}
