import CoreLocation
import Foundation
import Observation
import QuartzCore

/// One open flight video: its settings, the preview's playback, and the export.
///
/// All drawing happens on two queues of their own (`FlightFilm.preview` here and the
/// exporter's). The main actor only keeps time and passes values.
@MainActor
@Observable
final class FlightFilmModel {
    enum State: Equatable {
        /// The shaders and the globe's picture are being read.
        case preparing
        case ready
        /// The months or flights chosen leave nothing.
        case empty
        case failed
    }

    enum Export: Equatable {
        case none
        case running
        case failed
    }

    let year: Int
    /// All of the year's flights, before the options leave any out.
    let flights: [YearReviewStats.Flight]

    var options: FlightFilmOptions {
        didSet {
            guard options != oldValue else { return }
            options.save()
            showChange(from: oldValue)
            rebuild()
        }
    }

    var units: YearReviewUnits {
        didSet { if units != oldValue { rebuild() } }
    }

    private(set) var state: State = .preparing
    private(set) var scene: FlightFilmScene?
    private(set) var isPlaying: Bool
    private(set) var time = 0.0
    private(set) var export: Export = .none
    private(set) var exportProgress = 0.0
    /// The finished file, until the share sheet closes.
    var finishedVideo: URL?

    @ObservationIgnored private let countedCountries: Set<String>
    @ObservationIgnored private let stage = FlightFilmStage()
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTick: CFTimeInterval?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var needsDraw = false
    /// Only the newest rebuild may take the stage.
    @ObservationIgnored private var generation = 0
    /// The rebuild `scene` came from; behind `generation` while a newer one is under way.
    @ObservationIgnored private var builtGeneration = 0
    /// Save or share came before the last change was built, and waits for it.
    @ObservationIgnored private var exportsAfterRebuild = false
    @ObservationIgnored private var awaitedMoment: Moment?
    /// The preview was playing until a change to the title or the ending stopped it there.
    @ObservationIgnored private var playsOnAfterChange = false
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    /// The export stopped because Moves left the screen; it starts over on return.
    @ObservationIgnored private var resumesExport = false
    /// The person cancelled or closed the screen: whatever comes of the export is thrown away.
    @ObservationIgnored private var isExportUnwanted = false

    init(stats: YearReviewStats, options: FlightFilmOptions = .load(), units: YearReviewUnits = .current, isPlaying: Bool = true) {
        year = stats.year
        flights = stats.air.flights.sorted { $0.departure < $1.departure }
        countedCountries = Set(stats.countries.map(\.id))
        self.options = options
        self.units = units
        self.isPlaying = isPlaying
        // Nothing is built until the screen shows: SwiftUI makes a model each time the
        // parent view is evaluated and keeps only the first.
    }

    var duration: Double { scene?.plan.duration ?? 0 }

    var shownFlightCount: Int { scene?.plan.legs.filter { $0.kind == .flight }.count ?? 0 }

    // MARK: Building

    private func rebuild() {
        generation += 1
        let token = generation
        let flights = self.flights
        let year = self.year
        let counted = countedCountries
        let options = self.options
        let units = self.units
        stage.setNewest(token)
        stage.queue.async { [weak self, stage] in
            // A slider or a title being typed asks many times; only the last one matters.
            guard stage.isNewest(token) else { return }
            let plan = FlightFilmPlan(flights: flights, year: year, countedCountries: counted, options: options, timeZone: Self.zone)
            let scene = plan.map { plan in
                FlightFilmScene(plan: plan, units: units, outlines: stage.outlines(for: Set(plan.landings.map(\.countryCode))))
            }
            let isReady = stage.take(scene)
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.generation == token else { return }
                    self.finishRebuild(scene, isReady: isReady)
                }
            }
        }
    }

    private func finishRebuild(_ scene: FlightFilmScene?, isReady: Bool) {
        let earlier = self.scene
        self.scene = scene
        builtGeneration = generation
        state = scene == nil ? .empty : isReady ? .ready : .failed
        if exportsAfterRebuild {
            exportsAfterRebuild = false
            export = .none
            startExport()
        }
        guard let scene else { return }
        // The same flight stays on screen when the speed changes.
        if let earlier, earlier.plan.duration != scene.plan.duration, earlier.plan.duration > 0 {
            time = time / earlier.plan.duration * scene.plan.duration
        }
        time = min(time, scene.plan.duration)
        goToAwaitedMoment()
        updateFrameRate()
        needsDraw = true
    }

    nonisolated private static func zone(_ end: YearReviewStats.Endpoint) -> TimeZone {
        PlaceTimeZone.timeZone(at: CLLocationCoordinate2D(latitude: end.latitude, longitude: end.longitude))
            ?? FlightFilmPlan.nauticalZone(end)
    }

    // MARK: Playing

    func togglePlay() {
        if !isPlaying, time >= duration - 0.05 { time = 0 }
        isPlaying.toggle()
        playsOnAfterChange = false
        lastTick = nil
    }

    /// Dragging the slider; playback waits until it is let go.
    func seek(to moment: Double) {
        isPlaying = false
        playsOnAfterChange = false
        time = min(max(moment, 0), duration)
        needsDraw = true
    }

    private enum Moment { case title, finale }

    /// The words at either end pass quickly: changing them stops the preview there, once
    /// the scene with the change is built. Any other change, and Reset, plays on.
    private func showChange(from old: FlightFilmOptions) {
        let isReset = options == FlightFilmOptions()
        if !isReset, options.title != old.title || (options.showsTitle && !old.showsTitle) {
            awaitedMoment = .title
        } else if !isReset, options.showsFinale != old.showsFinale || options.showsCredit != old.showsCredit {
            awaitedMoment = .finale
        } else {
            if playsOnAfterChange {
                playsOnAfterChange = false
                isPlaying = true
                lastTick = nil
            }
            return
        }
        if isPlaying { playsOnAfterChange = true }
        isPlaying = false
    }

    private func goToAwaitedMoment() {
        guard let awaitedMoment, let plan = scene?.plan else { return }
        self.awaitedMoment = nil
        // A year without the opening title still has its words at the end.
        time = awaitedMoment == .title && plan.options.showsTitle ? plan.opening * 0.45 : plan.duration
    }

    func attach(_ layer: CAMetalLayer) {
        stage.setLayer(layer)
        needsDraw = true
    }

    /// The size the preview has on screen, in pixels.
    func setPreviewSize(width: CGFloat) {
        stage.setPixelWidth(Double(width))
        needsDraw = true
    }

    /// iOS lets no app draw with Metal in the background: the preview stops, and an export
    /// starts over on return.
    func setVisible(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        if visible {
            if generation == 0 { rebuild() }
            let link = CADisplayLink(target: LinkTarget { [weak self] in self?.tick($0) }, selector: #selector(LinkTarget.tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
            updateFrameRate()
            lastTick = nil
            needsDraw = true
            // Back before the stopped export has wound up: it starts over from there.
            if resumesExport, exportTask == nil {
                resumesExport = false
                startExport()
            }
        } else {
            link?.invalidate()
            link = nil
            if export == .running {
                resumesExport = true
                exportsAfterRebuild = false
                exportTask?.cancel()
            }
        }
    }

    private func updateFrameRate() {
        let rate = Float(options.framesPerSecond)
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    /// Keeps the display link from holding the model.
    private final class LinkTarget: NSObject {
        let action: @MainActor (CADisplayLink) -> Void
        init(_ action: @escaping @MainActor (CADisplayLink) -> Void) { self.action = action }
        @objc func tick(_ link: CADisplayLink) { MainActor.assumeIsolated { action(link) } }
    }

    private func tick(_ link: CADisplayLink) {
        // The export has the graphics chip to itself.
        guard state == .ready, export != .running else {
            lastTick = nil
            return
        }
        if isPlaying {
            if let lastTick {
                time += min(link.timestamp - lastTick, 0.1)
                if time >= duration {
                    // Rests on the last picture for a moment, then plays again.
                    if time >= duration + 1.2 { time = 0 }
                }
            }
            lastTick = link.timestamp
            needsDraw = true
        }
        guard needsDraw, stage.draw(at: min(time, duration - 0.001)) else { return }
        needsDraw = false
    }

    // MARK: Making the file

    func startExport() {
        guard let scene, state == .ready, exportTask == nil else { return }
        export = .running
        exportProgress = 0
        isExportUnwanted = false
        // Never the video of a moment ago: the file has the settings on screen.
        guard builtGeneration == generation else {
            exportsAfterRebuild = true
            return
        }
        let name = FlightFilmCopyKey.fileName.text(["year": String(year)])
        let report: @Sendable (Double) -> Void = { [weak self] value in
            guard let self else { return }
            Task { @MainActor in self.exportProgress = max(self.exportProgress, value) }
        }
        exportTask = Task { [weak self] in
            do {
                let url = try await FlightFilmExporter.makeVideo(of: scene, name: name, progress: report)
                guard let self else {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                self.exportTask = nil
                self.resumesExport = false
                self.export = .none
                if self.isExportUnwanted {
                    // Cancelled on the last frame.
                    try? FileManager.default.removeItem(at: url)
                } else {
                    self.finishedVideo = url
                }
            } catch {
                guard let self else { return }
                self.exportTask = nil
                if !self.isExportUnwanted, self.resumesExport || !self.isVisible {
                    // Cut off by leaving; the note stays up and the work starts over.
                    self.resumesExport = !self.isVisible
                    if self.isVisible { self.startExport() }
                    return
                }
                self.export = error is CancellationError ? .none : .failed
                if self.export == .failed {
                    MovesLogger(category: "FlightFilm").error("Flight video failed: \(String(describing: error))")
                }
            }
        }
    }

    func cancelExport() {
        resumesExport = false
        exportsAfterRebuild = false
        isExportUnwanted = true
        exportTask?.cancel()
        if exportTask == nil { export = .none }
    }

    func dismissExportFailure() { export = .none }

    func removeFinishedVideo() {
        if let finishedVideo { try? FileManager.default.removeItem(at: finishedVideo) }
        finishedVideo = nil
    }

    func releaseRebuildableMemory() {
        guard !isVisible else { return }
        stage.releaseGraphics()
        needsDraw = true
    }

    /// Closing the screen: nothing goes on without it.
    func close() {
        cancelExport()
        setVisible(false)
        resumesExport = false
    }
}

/// The preview's renderer and the queue it lives on. Everything below the lock's few flags
/// is touched on `queue` only.
final class FlightFilmStage: @unchecked Sendable {
    let queue = DispatchQueue(label: "FlightFilm.preview", qos: .userInitiated)

    private let lock = NSLock()
    private var newest = 0
    private var isBusy = false
    private var layer: CAMetalLayer?
    private var pixelWidth = 1080.0

    private var graphics: FlightFilmGraphics?
    private var scene: FlightFilmScene?
    private var renderer: FlightFilmRenderer?
    private var knownOutlines: [String: [[FlightFilmVector]]] = [:]

    func setNewest(_ token: Int) { lock.withLock { newest = max(newest, token) } }
    func isNewest(_ token: Int) -> Bool { lock.withLock { newest <= token } }
    func setLayer(_ layer: CAMetalLayer) { lock.withLock { self.layer = layer } }
    func setPixelWidth(_ width: Double) { lock.withLock { pixelWidth = width } }

    // MARK: On the queue

    func outlines(for codes: Set<String>) -> [String: [[FlightFilmVector]]] {
        let missing = codes.subtracting(knownOutlines.keys)
        if !missing.isEmpty {
            let polygons = OfflineVisitGeography.resolver?.polygonsByCountry() ?? [:]
            for code in missing { knownOutlines[code] = FlightFilmLines.outline(polygons: polygons[code] ?? []) }
        }
        return knownOutlines.filter { codes.contains($0.key) }
    }

    /// True when the scene can be drawn.
    func take(_ scene: FlightFilmScene?) -> Bool {
        self.scene = scene
        renderer = nil
        guard scene != nil else { return false }
        do {
            try makeRendererIfNeeded()
            return true
        } catch {
            MovesLogger(category: "FlightFilm").error("Flight video preview failed: \(String(describing: error))")
            return false
        }
    }

    /// As sharp as the screen shows it, and no larger than the HD video.
    private func makeRendererIfNeeded() throws {
        guard let scene else { return }
        let wanted = min(max(lock.withLock { pixelWidth } / scene.plan.layout.width, 0.25), 1)
        if let renderer, abs(renderer.scale - wanted) < 0.02 { return }
        let graphics = try self.graphics ?? FlightFilmGraphics.shared()
        self.graphics = graphics
        renderer = try FlightFilmRenderer(plan: scene.plan, units: scene.units, outlines: scene.outlines, scale: wanted, graphics: graphics)
    }

    // MARK: From the main actor

    /// Lets go of the Earth picture and the buffers while the screen is away; the next
    /// drawing reads them again.
    func releaseGraphics() {
        queue.async { [self] in
            renderer = nil
            graphics = nil
        }
    }

    /// Draws a moment onto the layer; false when the last one is still being drawn.
    func draw(at time: Double) -> Bool {
        let ready: Bool = lock.withLock {
            guard !isBusy, layer != nil else { return false }
            isBusy = true
            return true
        }
        guard ready else { return false }
        queue.async { [self] in
            defer { lock.withLock { isBusy = false } }
            autoreleasepool {
                guard let layer = lock.withLock({ layer }), (try? makeRendererIfNeeded()) != nil, let renderer,
                      let frame = try? renderer.frame(at: time) else { return }
                let size = CGSize(width: renderer.width, height: renderer.height)
                if layer.device == nil || layer.drawableSize != size {
                    layer.device = graphics?.device
                    layer.pixelFormat = .bgra8Unorm
                    layer.framebufferOnly = false
                    layer.drawableSize = size
                }
                renderer.present(frame, on: layer)
            }
        }
        return true
    }
}
