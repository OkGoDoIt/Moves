import Foundation

/// One attached photo, copied out of its `PhotoAttachment` so a gallery left open never
/// touches a row another context has deleted.
struct PhotoItem: Identifiable, Hashable, Sendable {
    /// `PHAsset.localIdentifier`.
    let id: String
    let capturedAt: Date
    /// The clock its time is shown on: the row's it belongs to, else where it was taken.
    let timeZone: TimeZone
    /// The clock where it was taken, by which the Photos app files it.
    var zoneTaken: TimeZone?
    var isFavorite = false
    /// Width over height.
    var aspect: Double = 1

    /// Oldest first, each photo once.
    static func items(from attachments: [PhotoAttachment], timeZone: TimeZone? = nil) -> [PhotoItem] {
        var seen: Set<String> = []
        return attachments
            .filter { seen.insert($0.assetLocalIdentifier).inserted }
            .map { attachment in
                let taken = attachment.placeTimeZone
                return PhotoItem(
                    id: attachment.assetLocalIdentifier,
                    capturedAt: attachment.capturedAt,
                    timeZone: timeZone ?? taken,
                    zoneTaken: taken
                )
            }
            .sorted { ($0.capturedAt, $0.id) < ($1.capturedAt, $1.id) }
    }

    /// Opens the Photos app on a search for the day the photo was taken.
    ///
    /// Apple documents no way in. Photos answers `photos-navigation://search?searchTerm=…`,
    /// found in the app itself and checked on iOS 27.0. Its links to a single photo
    /// (`asset?uuid=`) crash Photos there, so the search is as close as it gets. Photos
    /// reads the term only as far as a comma, so the date is written without one.
    var photosSearchURL: URL? {
        var link = URLComponents()
        link.scheme = "photos-navigation"
        link.host = "search"
        let day = PlaceClock.format(capturedAt, .dateTime.year().month(.wide).day(), in: zoneTaken ?? timeZone)
        link.queryItems = [URLQueryItem(name: "searchTerm", value: day.replacing(",", with: ""))]
        return link.url
    }
}

/// Chooses the few photos that stand for many.
///
/// Favorites go in first. Each further pick is a random one among the photos far in time
/// from every pick so far, so a burst of the same view gives one photo and not four. The
/// random order comes from the photo's identifier: the same photos are picked every time.
enum PhotoPicks {
    /// Up to `count` of `photos`: the one to show largest, then the others, oldest first.
    static func choose(_ count: Int, from photos: [PhotoItem]) -> [PhotoItem] {
        guard count > 0, !photos.isEmpty else { return [] }
        var chosen: [PhotoItem] = []
        add(from: photos.filter(\.isFavorite), to: &chosen, upTo: count)
        add(from: photos.filter { !$0.isFavorite }, to: &chosen, upTo: count)
        return [chosen[0]] + chosen.dropFirst().sorted { ($0.capturedAt, $0.id) < ($1.capturedAt, $1.id) }
    }

    private static func add(from photos: [PhotoItem], to chosen: inout [PhotoItem], upTo count: Int) {
        // Each photo with how long before or after the nearest pick it was taken.
        var pool = photos.map { photo in
            (photo: photo, rank: rank(photo.id), distance: chosen.map { distance(photo, $0) }.min() ?? .infinity)
        }
        while chosen.count < count, let farthest = pool.map(\.distance).max() {
            let index = pool.indices
                .filter { pool[$0].distance >= farthest / 2 }
                .min { pool[$0].rank < pool[$1].rank }
            guard let index else { return }
            let pick = pool.remove(at: index).photo
            chosen.append(pick)
            for other in pool.indices {
                pool[other].distance = min(pool[other].distance, distance(pool[other].photo, pick))
            }
        }
    }

    private static func distance(_ a: PhotoItem, _ b: PhotoItem) -> TimeInterval {
        abs(a.capturedAt.timeIntervalSince(b.capturedAt))
    }

    /// FNV-1a. `Hasher` is seeded anew at each launch, which would reshuffle the picks.
    private static func rank(_ id: String) -> UInt64 {
        id.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}

/// The gallery's sections: the parts of a visit, or the days of a trip.
struct PhotoGallerySection: Identifiable, Equatable {
    let photos: [PhotoItem]
    let isDay: Bool
    var id: String { photos[0].id }

    static let mostParts = 8

    /// A pause in the picture taking shorter than this never starts a section: two minutes
    /// on a short visit, a quarter of an hour on one of five hours.
    private static func shortestBreak(over photos: [PhotoItem]) -> TimeInterval {
        guard let first = photos.first, let last = photos.last else { return 0 }
        return max(2 * 60, last.capturedAt.timeIntervalSince(first.capturedAt) / 20)
    }

    /// `photos` oldest first. One day is cut at its longest breaks; more than one, by day.
    static func sections(of photos: [PhotoItem]) -> [PhotoGallerySection] {
        guard !photos.isEmpty else { return [] }
        let days = photos.map { TimelineDayFiling.dayKey(for: $0.capturedAt, in: $0.timeZone) }
        let isDay = Set(days).count > 1
        let starts: [Int]
        if isDay {
            starts = photos.indices.dropFirst().filter { days[$0] != days[$0 - 1] }
        } else {
            let pause = { (index: Int) in photos[index].capturedAt.timeIntervalSince(photos[index - 1].capturedAt) }
            let shortest = shortestBreak(over: photos)
            starts = photos.indices.dropFirst()
                .filter { pause($0) >= shortest }
                .sorted { pause($0) > pause($1) }
                .prefix(mostParts - 1)
                .sorted()
        }
        return zip([0] + starts, starts + [photos.count]).map { start, end in
            PhotoGallerySection(photos: Array(photos[start..<end]), isDay: isDay)
        }
    }

    var title: String {
        let first = photos[0]
        return PlaceClock.format(
            first.capturedAt,
            isDay ? .dateTime.weekday(.wide).month().day() : .dateTime.hour().minute(),
            in: first.timeZone
        )
    }

    enum Row: Identifiable, Equatable {
        /// One large photo beside two short rows of small ones.
        case lead(PhotoItem, [PhotoItem])
        case small([PhotoItem])

        var id: String {
            switch self {
            case .lead(let photo, _): "lead-\(photo.id)"
            case .small(let photos): "small-\(photos[0].id)"
            }
        }
    }

    /// The section laid out `columns` across. Enough photos to fill it get a large lead.
    func rows(columns: Int) -> [Row] {
        var rest = photos
        var rows: [Row] = []
        let beside = (columns - 2) * 2
        if beside > 0, photos.count > beside, let lead = PhotoPicks.choose(1, from: photos).first {
            rest.removeAll { $0.id == lead.id }
            rows.append(.lead(lead, Array(rest.prefix(beside))))
            rest.removeFirst(beside)
        }
        return rows + stride(from: 0, to: rest.count, by: columns).map {
            .small(Array(rest[$0..<min($0 + columns, rest.count)]))
        }
    }
}
