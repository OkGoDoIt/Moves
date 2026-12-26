import AVFoundation
import UIKit
import XCTest
@testable import Moves

/// The flight video: its settings survive updates, the plan counts and times flights the
/// way the year in review does, and the file is the size and length it says.
final class FlightFilmTests: XCTestCase {
    private typealias Flight = YearReviewStats.Flight
    private typealias Endpoint = YearReviewStats.Endpoint

    // Invented trips between real airports.
    private let lisbon = Endpoint(code: "LIS", name: "Lisbon", latitude: 38.77, longitude: -9.13, countryCode: "PT")
    private let london = Endpoint(code: "LHR", name: "London", latitude: 51.47, longitude: -0.45, countryCode: "GB")
    private let tokyo = Endpoint(code: "HND", name: "Tokyo", latitude: 35.55, longitude: 139.78, countryCode: "JP")
    private let porto = Endpoint(code: "OPO", name: "Porto", latitude: 41.24, longitude: -8.68, countryCode: "PT")

    private func moment(_ text: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: text))
    }

    private func flight(_ id: String, _ from: Endpoint, _ to: Endpoint, _ departure: String, _ arrival: String) throws -> Flight {
        Flight(id: id, departure: try moment(departure), arrival: try moment(arrival), from: from, to: to,
               meters: YearReviewFormat.meters(from: from, to: to), flightNumber: nil, source: .ledger)
    }

    /// Lisbon to Tokyo through London, then home from another airport.
    private func trip() throws -> [Flight] {
        [
            try flight("a", lisbon, london, "2025-03-01T08:00:00Z", "2025-03-01T10:40:00Z"),
            try flight("b", london, tokyo, "2025-03-01T13:00:00Z", "2025-03-02T02:50:00Z"),
            try flight("c", tokyo, london, "2025-03-20T02:00:00Z", "2025-03-20T16:20:00Z"),
            try flight("d", london, porto, "2025-03-21T04:00:00Z", "2025-03-21T06:20:00Z"),
            try flight("e", lisbon, london, "2025-06-10T08:00:00Z", "2025-06-10T10:40:00Z"),
        ]
    }

    private func plan(_ change: (inout FlightFilmOptions) -> Void = { _ in }) throws -> FlightFilmPlan {
        var options = FlightFilmOptions()
        change(&options)
        return try XCTUnwrap(FlightFilmPlan(flights: trip(), year: 2025, options: options))
    }

    // MARK: Wording

    func testEveryKeyHasWordingAndTheFileHasNoOther() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "FlightFilmCopy", withExtension: "json"))
        let entries = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        XCTAssertEqual(Set(entries.keys), Set(FlightFilmCopyKey.allCases.map(\.rawValue)))
        XCTAssertEqual(FlightFilmCopyKey.allCases.filter { !YearReviewCopy.has($0.rawValue) }, [])
        XCTAssertEqual(FlightFilmCopyKey.counted(1, one: .flightsOne, other: .flightsOther), "1 flight")
        XCTAssertEqual(FlightFilmCopyKey.counted(3, one: .flightsOne, other: .flightsOther), "3 flights")
    }

    // MARK: Settings

    func testSettingsKeepWhatTheyKnowAndFillInTheRest() throws {
        let older = Data(#"{"look":"atlas","shape":"wide","showsPlane":false,"pace":"warp","lastMonth":40}"#.utf8)
        let options = try JSONDecoder().decode(FlightFilmOptions.self, from: older)
        XCTAssertEqual(options.look, .atlas)
        XCTAssertEqual(options.shape, .wide)
        XCTAssertFalse(options.showsPlane)
        XCTAssertEqual(options.pace, .standard, "A choice this version does not know falls back")
        XCTAssertEqual(options.lastMonth, 12)
        XCTAssertTrue(options.showsFinale)
    }

    func testSettingsRoundTripAndForgetTheMonths() throws {
        let name = "FlightFilmTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(FlightFilmOptions.load(from: defaults), FlightFilmOptions())
        var options = FlightFilmOptions()
        options.look = .gold
        options.title = "Our year"
        options.excludedFlightIDs = ["a"]
        options.firstMonth = 3
        options.lastMonth = 5
        options.save(to: defaults)
        let loaded = FlightFilmOptions.load(from: defaults)
        XCTAssertEqual(loaded.look, .gold)
        XCTAssertEqual(loaded.title, "Our year")
        XCTAssertEqual(loaded.excludedFlightIDs, ["a"])
        XCTAssertEqual(loaded.firstMonth, 1)
        XCTAssertEqual(loaded.lastMonth, 12)
    }

    // MARK: The plan

    func testStopsAreToldApartByHowLongTheyLast() throws {
        let legs = try plan().legs
        XCTAssertEqual(legs.map(\.kind), [.flight, .flight, .flight, .flight, .ground, .flight])
        XCTAssertEqual(legs[0].stop, .layover)
        XCTAssertEqual(legs[1].stop, .stay)
        XCTAssertEqual(legs[2].stop, .stopover)
        XCTAssertEqual(legs[4].meters, 0, "The way between two airports is not flown")
    }

    func testCountsMatchTheFlights() throws {
        let plan = try plan()
        let end = plan.readout(at: plan.duration)
        XCTAssertEqual(end.flights, 5)
        XCTAssertEqual(end.airports, 4)
        // Portugal, Japan, and the UK on the last trip; the layovers alone would not count it.
        XCTAssertEqual(end.countries, 3)
        XCTAssertEqual(end.meters, try trip().reduce(0) { $0 + $1.meters }, accuracy: 1)
        XCTAssertEqual(end.finale, 1)
        XCTAssertEqual(plan.readout(at: 0).flights, 0)
        XCTAssertEqual(plan.landings.map(\.countryCode), ["PT", "JP", "GB"])
    }

    func testALayoverCountsOnlyWhenItIsMadeAVisit() throws {
        // Lisbon, London for two hours, Tokyo, London overnight, Porto. The year in review
        // counts no visit to the UK.
        let flights = Array(try trip().dropLast())
        func film(_ stops: FlightFilmOptions.ShortStops, counted: Set<String> = ["PT", "JP"]) throws -> FlightFilmPlan {
            var options = FlightFilmOptions()
            options.shortStops = stops
            return try XCTUnwrap(FlightFilmPlan(flights: flights, year: 2025, countedCountries: counted, options: options))
        }
        for stops in [FlightFilmOptions.ShortStops.hide, .label] {
            let plan = try film(stops)
            XCTAssertEqual(plan.landings.map(\.countryCode), ["PT", "JP"], "\(stops)")
            XCTAssertEqual(plan.legs.map(\.isPassedThrough), [true, false, true, false])
            XCTAssertEqual(plan.readout(at: plan.duration).countries, 2)
        }
        let plan = try film(.visit)
        XCTAssertEqual(plan.landings.map(\.countryCode), ["PT", "GB", "JP"], "Counted once, from the first landing")
        XCTAssertEqual(plan.landings[1].time, plan.legs[0].end)
        XCTAssertFalse(plan.legs.contains { $0.isPassedThrough })
        XCTAssertEqual(plan.legs[0].stop, .layover, "Still known for what it is")
        XCTAssertGreaterThan(plan.legs[0].hold, try self.plan().legs[0].hold, "Rests like any arrival")
        XCTAssertEqual(plan.readout(at: plan.legs[0].start).countries, 1)
        XCTAssertEqual(plan.readout(at: plan.legs[0].end).countries, 2)
        XCTAssertEqual(plan.readout(at: plan.duration).countries, 3)
        XCTAssertEqual(plan.readout(at: plan.duration).airports, 4, "Every airport was counted already")
        // A stay the year in review leaves out stays out: only short stops get past it.
        XCTAssertEqual(try self.plan().landings.count, 3)
        XCTAssertEqual(try film(.visit, counted: ["PT"]).landings.map(\.countryCode), ["PT", "GB"])
    }

    func testTheOldLayoverSwitchIsRead() throws {
        func stops(_ json: String) throws -> FlightFilmOptions.ShortStops {
            try JSONDecoder().decode(FlightFilmOptions.self, from: Data(json.utf8)).shortStops
        }
        XCTAssertEqual(try stops("{}"), .label)
        XCTAssertEqual(try stops(#"{"showsStopovers":true}"#), .label)
        XCTAssertEqual(try stops(#"{"showsStopovers":false}"#), .hide)
        XCTAssertEqual(try stops(#"{"showsStopovers":false,"shortStops":"visit"}"#), .visit)
        var options = FlightFilmOptions()
        options.shortStops = .visit
        XCTAssertEqual(try JSONDecoder().decode(FlightFilmOptions.self, from: JSONEncoder().encode(options)), options)
    }

    func testNumbersOnlyGoUp() throws {
        let plan = try plan()
        var last = plan.readout(at: 0)
        for step in 1...400 {
            let next = plan.readout(at: plan.duration * Double(step) / 400)
            XCTAssertGreaterThanOrEqual(next.meters, last.meters)
            XCTAssertGreaterThanOrEqual(next.flights, last.flights)
            XCTAssertGreaterThanOrEqual(next.airports, last.airports)
            XCTAssertGreaterThanOrEqual(next.countries, last.countries)
            XCTAssertGreaterThanOrEqual(next.day, last.day - 0.001)
            last = next
        }
    }

    func testTheLongestLengthIsKept() throws {
        for limit in FlightFilmOptions.LengthLimit.allCases {
            for pace in FlightFilmOptions.Pace.allCases {
                let plan = try XCTUnwrap(FlightFilmPlan(
                    flights: YearReviewStats.sample.air.flights, year: YearReviewStats.sample.year,
                    options: { var options = FlightFilmOptions(); options.lengthLimit = limit; options.pace = pace; return options }()))
                if let seconds = limit.seconds { XCTAssertLessThanOrEqual(plan.duration, seconds + 0.001) }
                XCTAssertGreaterThan(plan.finaleStart, plan.opening)
                for (leg, next) in zip(plan.legs, plan.legs.dropFirst()) {
                    XCTAssertGreaterThan(leg.end, leg.start)
                    XCTAssertGreaterThanOrEqual(next.start, leg.end)
                }
            }
        }
    }

    func testMonthsAndLeftOutFlights() throws {
        XCTAssertEqual(try plan { $0.firstMonth = 6 }.readout(at: 1_000).flights, 1)
        XCTAssertEqual(try plan { $0.excludedFlightIDs = ["b", "c"] }.readout(at: 1_000).flights, 3)
        var none = FlightFilmOptions()
        none.firstMonth = 8
        XCTAssertNil(FlightFilmPlan(flights: try trip(), year: 2025, options: none))
        XCTAssertNil(FlightFilmPlan(flights: [], year: 2025))
        // Turned off, the way between two airports only moves the camera.
        XCTAssertEqual(try plan { $0.showsGroundGaps = false }.legs[4].kind, .hidden)
    }

    func testAroundTheEarthComesUpWhenItIsFlown() throws {
        var flights: [Flight] = []
        for day in 1...5 {
            flights.append(try flight("out\(day)", lisbon, tokyo, "2025-0\(day)-01T08:00:00Z", "2025-0\(day)-01T22:00:00Z"))
            flights.append(try flight("back\(day)", tokyo, lisbon, "2025-0\(day)-20T08:00:00Z", "2025-0\(day)-20T22:00:00Z"))
        }
        let plan = try XCTUnwrap(FlightFilmPlan(flights: flights, year: 2025))
        XCTAssertEqual(plan.milestones.map(\.laps), Array(1...Int(plan.totalMeters / FlightFilmPlan.earthMeters)))
        for mark in plan.milestones {
            XCTAssertEqual(plan.readout(at: mark.time).meters, Double(mark.laps) * FlightFilmPlan.earthMeters, accuracy: 20_000)
            XCTAssertEqual(plan.readout(at: min(mark.time + 0.4, plan.finaleStart)).milestone?.laps, mark.laps)
        }
    }

    /// The plane stays in the picture, above the numbers, in every shape and camera.
    func testTheCameraKeepsThePlaneInView() throws {
        for shape in FlightFilmOptions.Shape.allCases {
            for camera in FlightFilmOptions.Camera.allCases {
                let plan = try plan {
                    $0.shape = shape
                    $0.camera = camera
                }
                for leg in plan.legs where leg.kind == .flight {
                    for step in 0...20 {
                        let time = leg.start + (leg.end - leg.start) * Double(step) / 20
                        let view = plan.camera(at: time)
                        let spot = plan.point(on: leg, plan.progress(of: leg, at: time))
                        XCTAssertTrue(view.sees(spot), "\(shape) \(camera)")
                        let place = view.project(spot)
                        XCTAssertTrue((0...plan.layout.width).contains(place.x), "\(shape) \(camera) x \(place.x)")
                        let bottom = plan.layout.wordsAtSide ? plan.layout.height : plan.layout.wordsTop
                        XCTAssertTrue((0...bottom).contains(place.y), "\(shape) \(camera) y \(place.y)")
                    }
                }
            }
        }
    }

    func testAFarApartPairOfPointsStillHasARouteBetween() {
        let a = FlightFilmMath.point(latitude: 10, longitude: 20)
        let middle = FlightFilmMath.slerp(a, a * -1, 0.5)
        XCTAssertEqual(FlightFilmMath.length(middle), 1, accuracy: 0.001)
        XCTAssertEqual(FlightFilmMath.angle(a, middle), .pi / 2, accuracy: 0.001)
    }

    // MARK: The picture and the file

    private func scene(_ options: FlightFilmOptions, stats: YearReviewStats = .sample, units: YearReviewUnits = .miles) throws -> FlightFilmScene {
        let plan = try XCTUnwrap(FlightFilmPlan(flights: stats.air.flights, year: stats.year,
                                                countedCountries: Set(stats.countries.map(\.id)), options: options))
        let polygons = OfflineVisitGeography.resolver?.polygonsByCountry() ?? [:]
        let outlines = Dictionary(uniqueKeysWithValues: Set(plan.landings.map(\.countryCode)).map {
            ($0, FlightFilmLines.outline(polygons: polygons[$0] ?? []))
        })
        return FlightFilmScene(plan: plan, units: units, outlines: outlines)
    }

    /// The shader and the painter read these in the same layout the buffers have.
    func testSegmentsAreFourVectors() {
        XCTAssertEqual(MemoryLayout<FlightFilmSegment>.stride, 64)
    }

    func testAFrameDrawsInEveryLook() throws {
        for look in FlightFilmOptions.Look.allCases {
            var options = FlightFilmOptions()
            options.look = look
            let scene = try scene(options)
            let renderer = try FlightFilmRenderer(plan: scene.plan, units: scene.units, outlines: scene.outlines,
                                                  scale: 0.25, graphics: FlightFilmGraphics.shared())
            let image = try renderer.image(at: scene.plan.duration * 0.5)
            XCTAssertEqual(image.width, 270)
            XCTAssertEqual(image.height, 480)
            XCTAssertGreaterThan(Self.spread(of: image), 20, "\(look) is a flat color")
        }
    }

    /// The difference between the darkest and brightest of a coarse grid of pixels.
    private static func spread(of image: CGImage) -> Int {
        guard let data = image.dataProvider?.data as Data? else { return 0 }
        let values = stride(from: 0, to: data.count - 4, by: 4 * 97).map { Int(data[$0 + 1]) }
        return (values.max() ?? 0) - (values.min() ?? 0)
    }

    func testTheFileIsAsLongAndLargeAsItSays() async throws {
        var options = FlightFilmOptions()
        options.shape = .square
        options.lengthLimit = .seconds15
        let scene = try scene(options)
        let url = try await FlightFilmExporter.makeVideo(of: scene, name: "flight-video-test")
        defer { try? FileManager.default.removeItem(at: url) }
        let asset = AVURLAsset(url: url)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds, scene.plan.duration, accuracy: 0.1)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1080))
    }

    func testStoppingAnExportLeavesNoFile() async throws {
        let scene = try scene(FlightFilmOptions())
        let task = Task { try await FlightFilmExporter.makeVideo(of: scene, name: "flight-video-stopped") }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("The export went on")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        let left = FileManager.default.temporaryDirectory.appendingPathComponent("FlightVideo/flight-video-stopped.mp4")
        XCTAssertFalse(FileManager.default.fileExists(atPath: left.path))
    }

    @MainActor
    private func openModel() async throws -> FlightFilmModel {
        var options = FlightFilmOptions()
        options.shape = .square
        options.lengthLimit = .seconds15
        let model = FlightFilmModel(stats: .sample, options: options, units: .miles, isPlaying: false)
        model.setVisible(true)
        try await wait(for: "the preview") { model.state == .ready }
        return model
    }

    @MainActor
    private func wait(for what: String, until isTrue: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(90)
        while !isTrue() {
            guard ContinuousClock.now < limit else { return XCTFail("Waited too long for \(what)") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Leaving Moves stops an export; coming back starts it over, however soon that is.
    @MainActor
    func testAnExportCutOffByLeavingIsMadeOnReturn() async throws {
        let model = try await openModel()
        defer { model.close() }
        model.startExport()
        try await wait(for: "the first frames") { model.exportProgress > 0 }
        model.setVisible(false)
        model.setVisible(true)
        XCTAssertEqual(model.export, .running)
        try await wait(for: "the video") { model.export != .running }
        XCTAssertEqual(model.export, .none)
        let file = try XCTUnwrap(model.finishedVideo)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        model.removeFinishedVideo()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    /// Sharing right after a change once made the video of the settings before it.
    @MainActor
    func testAVideoSharedRightAfterAChangeHasTheChange() async throws {
        let kept = FlightFilmOptions.load()
        defer { kept.save() }
        let model = try await openModel()
        defer { model.close() }
        model.options.shape = .wide
        model.startExport()
        XCTAssertEqual(model.export, .running)
        try await wait(for: "the video") { model.export != .running }
        let file = try XCTUnwrap(model.finishedVideo)
        defer { model.removeFinishedVideo() }
        let tracks = try await AVURLAsset(url: file).loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1920, height: 1080))
    }

    /// The ending is held still while its settings change; the next switch must not look dead.
    @MainActor
    func testThePreviewPlaysOnAfterTheEndingWasShown() async throws {
        let kept = FlightFilmOptions.load()
        defer { kept.save() }
        let model = try await openModel()
        defer { model.close() }
        model.togglePlay()
        XCTAssertTrue(model.isPlaying)
        model.options.showsCredit.toggle()
        XCTAssertFalse(model.isPlaying)
        model.options.showsPlane.toggle()
        XCTAssertTrue(model.isPlaying)
        model.togglePlay()
        model.options.showsCredit.toggle()
        model.options.showsPlane.toggle()
        XCTAssertFalse(model.isPlaying, "The person had paused it")
    }

    @MainActor
    func testACancelledExportStaysCancelled() async throws {
        let model = try await openModel()
        defer { model.close() }
        model.startExport()
        try await wait(for: "the first frames") { model.exportProgress > 0 }
        model.setVisible(false)
        model.cancelExport()
        model.setVisible(true)
        try await wait(for: "the stop") { model.export != .running }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(model.export, .none)
        XCTAssertNil(model.finishedVideo)
    }

    /// Opt-in: stills of every look and shape, and the default video, from the invented
    /// sample year. `TEST_RUNNER_FLIGHT_FILM_RENDER_DIR=<folder> xcodebuild test …`
    func testRenderStillsToFolder() async throws {
        guard let folder = ProcessInfo.processInfo.environment["FLIGHT_FILM_RENDER_DIR"], !folder.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_FLIGHT_FILM_RENDER_DIR to draw the stills")
        }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func write(_ name: String, _ scene: FlightFilmScene, _ moments: [(String, Double)]) throws {
            let renderer = try FlightFilmRenderer(plan: scene.plan, units: scene.units, outlines: scene.outlines,
                                                  scale: 1, graphics: FlightFilmGraphics.shared())
            for (label, time) in moments {
                let image = UIImage(cgImage: try renderer.image(at: time))
                let data = try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
                try data.write(to: directory.appendingPathComponent("\(name)-\(label).jpg"))
            }
        }
        func moments(_ plan: FlightFilmPlan) -> [(String, Double)] {
            let long = plan.legs.filter { $0.kind == .flight }.max { $0.angle < $1.angle } ?? plan.legs[0]
            return [("1title", plan.opening * 0.4), ("2flying", (long.start + long.end) / 2), ("3landed", long.end + long.hold * 0.5),
                    ("4end", plan.duration - 0.1)]
        }
        for shape in FlightFilmOptions.Shape.allCases {
            for look in FlightFilmOptions.Look.allCases {
                var options = FlightFilmOptions()
                options.look = look
                options.shape = shape
                let scene = try scene(options)
                try write("\(shape.rawValue)-\(look.rawValue)", scene, moments(scene.plan))
            }
        }
        var sparse = FlightFilmOptions()
        sparse.showsDate = false
        sparse.showsCounts = false
        sparse.showsMilestones = false
        sparse.showsYearBar = false
        sparse.placeNames = .both
        sparse.title = "Two of us around the world"
        let few = try scene(sparse)
        try write("option-fewrows", few, moments(few.plan))
        let both = try scene(FlightFilmOptions(), units: .both(first: .miles))
        try write("option-bothunits", both, moments(both.plan))
        let names = try? scene(FlightFilmOptions(), stats: .sampleLongNames)
        if let names { try write("option-longnames", names, moments(names.plan)) }

        let standard = try scene(FlightFilmOptions())
        let video = try await FlightFilmExporter.makeVideo(of: standard, name: "sample")
        let target = directory.appendingPathComponent("sample.mp4")
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: video, to: target)
    }
}
