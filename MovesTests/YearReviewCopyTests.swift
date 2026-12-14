import AVFoundation
import XCTest
import SwiftUI
@testable import Moves

/// The story frames' wording: `YearReviewCopy.json` holds every key the frames use, and
/// the sentences the frames build from it come out whole for every kind of year.
final class YearReviewCopyTests: XCTestCase {
    private func entries(_ name: String) throws -> [String: String] {
        let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "json"), "\(name).json is not in the app bundle")
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    }

    func testBothCopyFilesParse() throws {
        for name in YearReviewCopy.files {
            XCTAssertFalse(try entries(name).isEmpty, "\(name).json is empty")
        }
    }

    func testStoryCopyHasNoEmptyText() throws {
        let empty = try entries("YearReviewCopy").filter { $0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        // The list separator is spaces around a dot; nothing may be blank.
        XCTAssertEqual(empty.keys.sorted(), [])
    }

    func testEveryKeyTheFramesUseIsInTheFile() throws {
        let story = try entries("YearReviewCopy")
        XCTAssertEqual(YearReviewCopyKeys.allKeys.filter { story[$0] == nil }, [], "Keys without text in YearReviewCopy.json")
        XCTAssertEqual(YearReviewCopyKeys.allKeys.filter { !YearReviewCopy.has($0) }, [], "Keys the loaded table lacks")
        XCTAssertEqual(Set(YearReviewCopyKeys.allKeys).count, YearReviewCopyKeys.allKeys.count)
    }

    func testTheFileHasNoKeyTheFramesDoNotKnow() throws {
        let unknown = Set(try entries("YearReviewCopy").keys).subtracting(YearReviewCopyKeys.allKeys)
        XCTAssertEqual(unknown.sorted(), [])
    }

    func testTheNamesTheDataLayerReadsArePresent() throws {
        let story = try entries("YearReviewCopy")
        let modes = ["walking", "running", "cycling", "automotive", "train", "boat", "swimming", "unknown"].map { "mode.\($0)" }
        let options = ["motorbike", "bus", "walking", "running", "cycling", "automotive", "train", "boat"].map { "option.\($0)" }
        let names = ["flight.unknownPlace", "flights.note.notInLedger", "question.tripGroup.elsewhere"]
        XCTAssertEqual((modes + options + names).filter { story[$0] == nil }, [])
    }

    func testCountedPhrasesHaveBothForms() throws {
        let story = try entries("YearReviewCopy")
        for stem in YearReviewCopyKeys.pluralStems {
            XCTAssertNotNil(story[stem + ".one"], stem)
            XCTAssertNotNil(story[stem + ".other"], stem)
        }
        XCTAssertEqual(YearReviewCopyKey.coverCalloutCitiesOne.counted(1, ["count": "1"]), "1 city")
        XCTAssertEqual(YearReviewCopyKey.coverCalloutCitiesOne.counted(75, ["count": "75"]), "75 cities")
    }

    /// Every sentence a frame builds, for every sample year and both units: no
    /// placeholder left unfilled and no key showing through.
    func testFrameTextIsWholeForEveryKindOfYear() {
        let years: [(String, YearReviewStats)] = [
            ("full", .sample), ("one country", .sampleOneCountry), ("long names", .sampleLongNames),
            ("no cities", .sampleNoCities), ("no rhythm", .sampleNoRhythm), ("no flights", .sampleNoFlights)
        ]
        let dotted = YearReviewCopyKeys.allKeys.filter { $0.contains(".") }
        for (name, stats) in years {
            for units in [YearReviewUnits.miles, .kilometers] {
                var text = ""
                dump(YearReviewCoverModel(stats: stats, units: units), to: &text)
                dump(YearReviewCountriesModel(stats: stats), to: &text)
                dump(YearReviewCitiesModel(stats: stats), to: &text)
                dump(YearReviewTransportModel(stats: stats, units: units), to: &text)
                dump(YearReviewRhythmModel(stats: stats, units: units), to: &text)
                XCTAssertFalse(text.contains("{"), "\(name): a placeholder was left unfilled")
                for key in dotted {
                    XCTAssertFalse(text.contains("\"\(key)\""), "\(name): the key \(key) is showing instead of its text")
                }
            }
        }
    }

    func testFrameChoicesFollowTheData() {
        XCTAssertEqual(YearReviewCountriesModel(stats: .sampleOneCountry).layout, .single)
        XCTAssertEqual(YearReviewCountriesModel(stats: .sample).layout, .versus)
        XCTAssertEqual(YearReviewCountriesModel(stats: .sampleNoCities).layout, .empty)
        XCTAssertLessThanOrEqual(YearReviewCountriesModel(stats: .sample).stamps.count, YearReviewCountriesModel.maximumStamps)

        // Cities use the qualifying list only.
        XCTAssertEqual(YearReviewCitiesModel(stats: .sample).total, YearReviewFormat.count(YearReviewStats.sample.qualifyingCities.count))
        XCTAssertTrue(YearReviewCitiesModel(stats: .sampleNoCities).isEmpty)

        let full = YearReviewTransportModel(stats: .sample, units: .miles)
        XCTAssertLessThanOrEqual(full.rows.count, YearReviewTransportModel.maximumRows)
        XCTAssertEqual(full.rows.last?.kind, .unidentified, "Unidentified distance above 3% gets its own row")
        XCTAssertEqual(full.flourish, .marathons)
        XCTAssertTrue(full.stickyIsSteps)
        let quiet = YearReviewTransportModel(stats: .sampleOneCountry, units: .miles)
        XCTAssertFalse(quiet.isBoardingPass)
        XCTAssertFalse(quiet.stickyIsSteps)
        XCTAssertEqual(quiet.flourish, .biggestMonth)
        XCTAssertNil(quiet.rows.first { $0.kind == .unidentified })

        XCTAssertTrue(YearReviewRhythmModel(stats: .sample, units: .miles).hasRhythm)
        XCTAssertFalse(YearReviewRhythmModel(stats: .sampleNoRhythm, units: .miles).hasRhythm)
    }

    /// Both units: every distance carries both, each with its own unit, and the sentences
    /// close up around the unit they no longer need.
    func testBothUnitsShowEachDistanceTwice() {
        let english = Locale(identifier: "en_US")
        let both = YearReviewUnits.both(first: .miles)
        XCTAssertEqual(YearReviewFormat.distance(1_609_344, both, locale: english), "1,000 mi / 1,609 km")
        let parts = try? XCTUnwrap(YearReviewFormat.bothParts(YearReviewFormat.distance(1_609_344, both, locale: english)))
        XCTAssertEqual(parts?.map(\.unit), ["mi", "km"])
        XCTAssertEqual(both.short, "")
        XCTAssertEqual(YearReviewCopyKey.footMonthsPeak.text(["month": "May", "distance": "3 mi / 5 km", "unit": both.short]),
                       "May: 3 mi / 5 km")
        XCTAssertNil(YearReviewFormat.bothParts("40,783"))
    }

    func testNumbersReadAsTheFramesPrintThem() {
        let english = Locale(identifier: "en_US")
        XCTAssertEqual(YearReviewFormat.count(40_783, locale: english), "40,783")
        XCTAssertEqual(YearReviewFormat.duration(4 * 86_400 + 5 * 3_600), "4d 5h")
        XCTAssertEqual(YearReviewFormat.duration(11 * 3_600), "11h")
        XCTAssertEqual(YearReviewFormat.duration(72 * 60), "1h 12m")
        XCTAssertEqual(YearReviewFormat.percent(0.52), "52%")
        XCTAssertEqual(YearReviewFormat.signedPercent(0.16), "+16%")
        XCTAssertEqual(YearReviewFormat.hourRange(startingAt: 23, uses12HourClock: false), "23–0")
        XCTAssertEqual(YearReviewFormat.earthLaps(40_075_017), 1, accuracy: 0.0001)
        XCTAssertEqual(YearReviewFormat.distance(1_609.344 * 3_381, .miles, locale: english), "3,381")
        XCTAssertEqual(YearReviewFormat.distance(42_195, .kilometers, locale: english), "42")
    }

    func testRoutesAreDrawnOnceWhicheverWayTheyWereFlown() {
        let lines = YearReviewRouteLine.lines(for: .sample)
        XCTAssertEqual(lines.count, 8)
        XCTAssertEqual(lines.first?.isTop, true)
        XCTAssertEqual(lines.filter(\.isTop).count, 1)
        XCTAssertEqual(lines.reduce(0) { $0 + $1.count }, YearReviewStats.sample.air.flights.count)
    }

    func testTheMapCentersWhereTheYearWas() {
        // Lisbon and Tokyo: the short way round is over Asia, not the Pacific.
        let eurasia = YearReviewMapWindow.fitting([(38.7, -9.1), (35.7, 139.7)], aspect: 1.8, minimumSpan: 100)
        XCTAssertEqual(eurasia.centerLongitude, 65.3, accuracy: 0.5)
        // Saigon and San Francisco: Pacific-centered.
        let pacific = YearReviewMapWindow.fitting([(10.8, 106.7), (37.8, -122.4)], aspect: 1.8, minimumSpan: 100)
        XCTAssertEqual(abs(pacific.centerLongitude), 172.2, accuracy: 0.6)
        let point = pacific.point(latitude: 37.8, longitude: -122.4, in: CGRect(x: 0, y: 0, width: 1_000, height: 500))
        XCTAssertGreaterThan(point.x, 500, "San Francisco is east of a Pacific center")
        XCTAssertLessThan(point.x, 1_000)
    }

    func testThePathReaderDrawsTheIcons() {
        for name in YearReviewIconName.allCases {
            let bounds = YearReviewSVGPath.path(name.pathData).boundingRect
            XCTAssertFalse(bounds.isNull || bounds.isEmpty, name.rawValue)
            XCTAssertTrue(CGRect(x: -2, y: -2, width: 68, height: 68).contains(bounds), "\(name.rawValue) leaves its 64-unit box: \(bounds)")
        }
        // A relative arc: a half circle from (10, 50) to (90, 50) over the top.
        let arc = YearReviewSVGPath.path("M10 50 a40 40 0 0 1 80 0").boundingRect
        XCTAssertEqual(arc.minY, 10, accuracy: 0.5)
        XCTAssertEqual(arc.width, 80, accuracy: 0.5)
    }

    /// The video holds every frame at the story's size, for as long as the timing says.
    func testVideoIsTheStoryAtStorySize() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let colors: [UIColor] = [.red, .blue, .green]
        let images = colors.map { color in
            UIGraphicsImageRenderer(size: YearReviewCanvasSize.size, format: format).image { context in
                color.setFill()
                context.fill(CGRect(origin: .zero, size: YearReviewCanvasSize.size))
            }
        }
        let url = try await YearReviewVideoRenderer.makeVideo(from: images, name: "year-review-test")
        defer { try? FileManager.default.removeItem(at: url) }
        let asset = AVURLAsset(url: url)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds, YearReviewVideoRenderer.duration(frameCount: 3), accuracy: 0.1)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, YearReviewCanvasSize.size)
    }

    /// Opt-in: draws every frame for every sample year as PNGs, for checking the frames
    /// beside the mockups. `TEST_RUNNER_YEAR_REVIEW_RENDER_DIR=<folder> xcodebuild test …`
    @MainActor
    func testRenderEveryFrameToFolder() async throws {
        guard let folder = ProcessInfo.processInfo.environment["YEAR_REVIEW_RENDER_DIR"], !folder.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_YEAR_REVIEW_RENDER_DIR to draw the frames")
        }
        let only = ProcessInfo.processInfo.environment["YEAR_REVIEW_RENDER_ONLY"]
            .map { Set($0.split(separator: ",").map(String.init)) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let years: [(String, YearReviewStats, YearReviewUnits)] = [
            ("sample", .sample, .miles),
            ("km", .sample, .kilometers),
            ("onecountry", .sampleOneCountry, .miles),
            ("longnames", .sampleLongNames, .miles),
            ("nocities", .sampleNoCities, .miles),
            ("norhythm", .sampleNoRhythm, .miles),
            ("noflights", .sampleNoFlights, .miles),
            ("both", .sample, .both(first: .miles)),
        ]
        for (name, stats, units) in years where only == nil || only!.contains(name) {
            let context = await YearReviewRenderer.context(for: stats, units: units)
            if name == "sample" {
                let stills = await YearReviewRenderer.images(frames: YearReviewFrame.frames(for: .scrapbook), context: context)
                let video = try await YearReviewVideoRenderer.makeVideo(from: stills, name: "sample-video")
                let target = directory.appendingPathComponent("sample-video.mp4")
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: video, to: target)
            }
            for frame in YearReviewFrame.allCases {
                let renderer = ImageRenderer(content: YearReviewFrameView(frame: frame, context: context))
                renderer.scale = 1
                renderer.isOpaque = true
                renderer.proposedSize = ProposedViewSize(YearReviewCanvasSize.size)
                let image = try XCTUnwrap(renderer.uiImage, "\(name) \(frame.rawValue)")
                let data = try XCTUnwrap(image.pngData())
                try data.write(to: directory.appendingPathComponent("\(name)-\(frame.rawValue).png"))
            }
        }
    }
}
