import XCTest
@testable import Moves

final class PhotoPicksTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_797_000_000)
    private let zone = TimeZone(identifier: "America/Los_Angeles")!

    private func photo(_ id: String, minute: Double, favorite: Bool = false) -> PhotoItem {
        PhotoItem(id: id, capturedAt: start.addingTimeInterval(minute * 60), timeZone: zone, isFavorite: favorite)
    }

    /// Bursts of near-identical shots at the given minutes, five seconds apart.
    private func bursts(_ sizes: [(minute: Double, count: Int)]) -> [PhotoItem] {
        sizes.flatMap { burst in
            (0..<burst.count).map { photo("m\(Int(burst.minute))-\($0)", minute: burst.minute + Double($0) / 12) }
        }
    }

    private func burstNames(_ picks: [PhotoItem]) -> [String] {
        picks.map { String($0.id.prefix { $0 != "-" }) }
    }

    func testEveryBurstIsSeenOnceBeforeAnyIsSeenTwice() {
        let photos = bursts([(0, 24), (25, 11), (48, 9), (73, 10), (101, 5)])
        let picks = PhotoPicks.choose(5, from: photos)
        XCTAssertEqual(Set(burstNames(picks)), ["m0", "m25", "m48", "m73", "m101"])
        // The same photos each time, whatever order the store hands them over in.
        XCTAssertEqual(picks, PhotoPicks.choose(5, from: photos.reversed()))
        // The lead comes first; the others read in the order they were taken.
        XCTAssertEqual(picks.dropFirst().map(\.capturedAt), picks.dropFirst().map(\.capturedAt).sorted())
    }

    func testFavoritesGoInFirstAndLead() {
        var photos = bursts([(0, 24), (25, 11), (48, 9), (73, 10)])
        photos[3].isFavorite = true
        photos[40].isFavorite = true
        let picks = PhotoPicks.choose(4, from: photos)
        XCTAssertTrue(picks[0].isFavorite)
        XCTAssertEqual(picks.filter(\.isFavorite).count, 2)
        XCTAssertEqual(Set(burstNames(picks)), ["m0", "m25", "m48", "m73"])

        // More favorites than tiles: spread over the visit as well.
        let many = photos.map { photo in
            var photo = photo
            photo.isFavorite = true
            return photo
        }
        XCTAssertEqual(Set(burstNames(PhotoPicks.choose(4, from: many))).count, 4)
    }

    func testFewPhotosAreAllShown() {
        let photos = bursts([(0, 3)])
        XCTAssertEqual(Set(PhotoPicks.choose(5, from: photos)), Set(photos))
        XCTAssertEqual(PhotoPicks.choose(5, from: []), [])
        // Taken at the same second, as copies and Live Photo edits are.
        let same = (0..<6).map { photo("s\($0)", minute: 0) }
        XCTAssertEqual(PhotoPicks.choose(5, from: same).count, 5)
    }

    func testGalleryIsCutAtBreaksWithinADayAndByDayOnATrip() {
        let visit = PhotoGallerySection.sections(of: bursts([(0, 24), (25, 11), (28, 2), (73, 10)]))
        XCTAssertEqual(visit.map(\.photos.count), [24, 13, 10])
        // A photo every quarter of an hour doesn't become a heading each.
        let sparse = (0..<20).map { photo("p\($0)", minute: Double($0) * 15) }
        XCTAssertLessThanOrEqual(PhotoGallerySection.sections(of: sparse).count, PhotoGallerySection.mostParts)

        let trip = PhotoGallerySection.sections(of: bursts([(0, 3), (60, 3), (24 * 60, 4)]))
        XCTAssertEqual(trip.map(\.photos.count), [6, 4])
        XCTAssertTrue(trip.allSatisfy(\.isDay))
    }

    /// A photo from Sydney, shown on a phone in California: Photos has it a day later.
    func testPhotosSearchNamesTheDayWhereThePhotoWasTaken() throws {
        var photo = photo("a", minute: 0)
        photo.zoneTaken = TimeZone(identifier: "Australia/Sydney")
        let link = try XCTUnwrap(photo.photosSearchURL)
        XCTAssertEqual(link.scheme, "photos-navigation")
        let term = try XCTUnwrap(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first?.value)
        XCTAssertFalse(term.contains(","))
        let day = Calendar(identifier: .gregorian).dateComponents(in: photo.zoneTaken!, from: photo.capturedAt)
        XCTAssertTrue(term.contains("\(day.day!)") && term.contains("\(day.year!)"), term)
    }

    func testGalleryRowsHoldEveryPhotoOnce() {
        for count in [1, 4, 5, 6, 23] {
            let section = PhotoGallerySection(photos: bursts([(0, count)]), isDay: false)
            for columns in [4, 7] {
                let shown = section.rows(columns: columns).flatMap { row -> [PhotoItem] in
                    switch row {
                    case .lead(let lead, let others): [lead] + others
                    case .small(let photos): photos
                    }
                }
                XCTAssertEqual(shown.count, count)
                XCTAssertEqual(Set(shown), Set(section.photos))
            }
        }
    }
}
