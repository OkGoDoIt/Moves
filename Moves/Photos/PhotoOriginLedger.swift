import CoreLocation
import Foundation

/// How a library photo came to be there, as far as can be told.
enum PhotoOrigin: String, Codable, Sendable {
    /// Taken with the owner's phone and in the library since that moment.
    case camera
    /// Taken with the owner's phone and added later, by a backup or a move between libraries.
    case archive
    /// Part of a large backup, from a time with nothing else to check it against.
    case presumed
    /// Another copy of a photo the owner's phone took.
    case duplicate
    /// Taken by a phone that is not the owner's.
    case otherDevice
    /// Saved, sent by someone, or of unknown origin.
    case received

    /// Says where the owner was.
    var isOwn: Bool {
        switch self {
        case .camera, .archive, .presumed: true
        case .duplicate, .otherDevice, .received: false
        }
    }

    /// How far a photo of this origin is believed when two disagree.
    var trust: Int {
        switch self {
        case .camera: 3
        case .archive: 2
        case .presumed: 1
        case .duplicate, .otherDevice, .received: 0
        }
    }
}

/// One library item, with what PhotoKit keeps about it without opening the file.
struct LibraryRollEntry: Sendable, Equatable, Codable {
    var capturedAt: Date
    var addedAt: Date
    /// The counter in a camera file name, with or without a backup's suffix.
    var number: Int?
    var isScreenshot: Bool
    var place: PhotoPlace?

    var wasAddedWhenTaken: Bool {
        PhotoCaptureClassifier.isCameraCapture(capturedAt: capturedAt, addedAt: addedAt)
    }
}

/// Decides for every photo in the library whether it says where the owner was.
///
/// A photo added the moment it was taken is judged by the owner's camera counter
/// (`OwnDeviceLedger`). A photo added later came from a backup, a computer, or another
/// person. Those keep the number the camera gave them, so they are put on one counter with
/// everything else, ordered by when they were taken: the owner's older phones count
/// straight on from each other and carry the owner's screenshots, and a partner's or a
/// friend's photos run alongside on other counters.
///
/// Photos from before the owner's counter begins have nothing to be compared with. They
/// count when they came in a large backup covering months, which is somebody moving their
/// own library, and not when they arrived a few at a time.
struct PhotoOriginLedger: Sendable, Codable {
    /// Items added in a day, over a span of capture dates, that make it a backup.
    static let backupMinimumItems = 200
    static let backupMinimumSpan: TimeInterval = 180 * 24 * 60 * 60
    /// Within this many days of the owner's own photos, an unrecognized one is someone else's.
    static let activityReach = 7
    /// A copy can be shifted by a time zone, never by more than this.
    static let duplicateReach: TimeInterval = 14 * 60 * 60 + 60

    /// Judges photos added when they were taken.
    let camera: OwnDeviceLedger
    /// Judges photos added later, by capture time.
    let archive: OwnDeviceLedger
    /// When each counter value was used by a photo added as it was taken, in order.
    private let liveTimes: [Int: [TimeInterval]]
    /// Days on which the owner's own phone took something.
    private let activeDays: Set<Int>
    /// Days on which a backup was added.
    private let backupDays: Set<Int>
    /// Copies whose capture time a backup shifted by a time zone (`ShiftedCopies`).
    private let shifted: Set<Int64>

    /// A run is recognized by what surrounds it, so some weeks either side are read too.
    static func span(around interval: DateInterval) -> DateInterval {
        let margin: TimeInterval = 45 * 24 * 60 * 60
        return DateInterval(
            start: interval.start.addingTimeInterval(-margin),
            end: interval.end.addingTimeInterval(margin)
        )
    }

    /// `span` in pieces small enough to read in a few seconds each, newest first.
    static func pieces(of span: DateInterval) -> [DateInterval] {
        var pieces: [DateInterval] = []
        var end = span.end
        while end > span.start {
            let start = max(end.addingTimeInterval(-90 * 24 * 60 * 60), span.start)
            pieces.append(DateInterval(start: start, end: end))
            end = start
        }
        return pieces
    }

    /// File names could be read and the owner's phone was recognized by them.
    var recognizesDevices: Bool { camera.ownItemCount > 0 }

    init(entries: [LibraryRollEntry]) {
        var cameraRoll: [CameraRollEntry] = []
        var liveTimes: [Int: [TimeInterval]] = [:]
        var liveDays = Set<Int>()
        var added: [Int: (count: Int, first: TimeInterval, last: TimeInterval)] = [:]
        for entry in entries {
            if entry.wasAddedWhenTaken {
                liveDays.insert(Self.day(entry.capturedAt))
                guard let number = entry.number else { continue }
                cameraRoll.append(
                    CameraRollEntry(addedAt: entry.addedAt, number: number, isScreenshot: entry.isScreenshot)
                )
                liveTimes[number, default: []].append(entry.capturedAt.timeIntervalSinceReferenceDate)
            } else {
                let time = entry.capturedAt.timeIntervalSinceReferenceDate
                var day = added[Self.day(entry.addedAt)] ?? (0, time, time)
                day.count += 1
                day.first = min(day.first, time)
                day.last = max(day.last, time)
                added[Self.day(entry.addedAt)] = day
            }
        }
        for number in liveTimes.keys {
            liveTimes[number]?.sort()
        }
        self.liveTimes = liveTimes
        backupDays = Set(
            added.filter { $0.value.count >= Self.backupMinimumItems && $0.value.last - $0.value.first >= Self.backupMinimumSpan }
                .keys
        )

        let camera = OwnDeviceLedger(entries: cameraRoll)
        self.camera = camera

        let shifted = ShiftedCopies.find(in: entries)
        self.shifted = shifted

        // Copies of one photo share a second and a number; one entry stands for them all.
        // A copy a backup shifted by hours would read as a second phone on the same counter
        // and split the owner's run, so it is left out.
        var seen = Set<SlotKey>()
        var everything: [CameraRollEntry] = []
        for entry in entries {
            guard let number = entry.number else { continue }
            if !entry.wasAddedWhenTaken, Self.isNear(liveTimes[number], entry.capturedAt) { continue }
            if shifted.contains(ShiftedCopies.key(entry.capturedAt, number)) { continue }
            let second = Self.second(entry.capturedAt)
            guard seen.insert(SlotKey(second: second, number: number)).inserted else { continue }
            everything.append(
                CameraRollEntry(addedAt: second, number: number, isScreenshot: entry.isScreenshot, place: entry.place)
            )
        }
        let archive = OwnDeviceLedger(entries: everything, configuration: .archive)
        self.archive = archive

        if camera.ownItemCount > 0 || archive.ownItemCount > 0 {
            var days = Set<Int>()
            for entry in entries {
                guard let number = entry.number else { continue }
                let second = Self.second(entry.capturedAt)
                let isOwn = entry.wasAddedWhenTaken
                    ? camera.contains(addedAt: entry.addedAt, number: number)
                    : archive.contains(addedAt: second, number: number)
                if isOwn, !archive.isContested(addedAt: second, number: number) {
                    days.insert(Self.day(entry.capturedAt))
                }
            }
            activeDays = days
        } else {
            activeDays = liveDays
        }
    }

    func origin(capturedAt: Date, addedAt: Date?, number: Int?) -> PhotoOrigin {
        guard let addedAt else { return .received }
        if PhotoCaptureClassifier.isCameraCapture(capturedAt: capturedAt, addedAt: addedAt) {
            // Without names, or screenshots to know the owner's phone by, a photo added
            // when it was taken keeps counting as the owner's.
            guard recognizesDevices else { return .camera }
            guard let number else { return .received }
            let isOwn = camera.contains(addedAt: addedAt, number: number)
                && !archive.isContested(addedAt: Self.second(capturedAt), number: number)
            return isOwn ? .camera : .otherDevice
        }
        if let number {
            if Self.isNear(liveTimes[number], capturedAt) { return .duplicate }
            // Its time is wrong; the copy at the right time, or the run around it, says the place.
            if shifted.contains(ShiftedCopies.key(capturedAt, number)) { return .duplicate }
            if archive.contains(addedAt: Self.second(capturedAt), number: number) { return .archive }
        }
        if isActive(around: capturedAt) {
            return number == nil ? .received : .otherDevice
        }
        return isBackup(addedAt) ? .presumed : .received
    }

    private func isActive(around date: Date) -> Bool {
        let day = Self.day(date)
        return (day - Self.activityReach...day + Self.activityReach).contains { activeDays.contains($0) }
    }

    /// A backup runs past midnight, and its tail is a small day of its own.
    private func isBackup(_ addedAt: Date) -> Bool {
        let day = Self.day(addedAt)
        return (day - 1...day + 1).contains { backupDays.contains($0) }
    }

    private static func isNear(_ times: [TimeInterval]?, _ date: Date) -> Bool {
        guard let times else { return false }
        let time = date.timeIntervalSinceReferenceDate
        let next = times.partitioningIndex { $0 > time - duplicateReach }
        return next < times.count && times[next] < time + duplicateReach
    }

    private static func day(_ date: Date) -> Int {
        Int((date.timeIntervalSinceReferenceDate / 86_400).rounded(.down))
    }

    private static func second(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.rounded(.down))
    }

    private struct SlotKey: Hashable {
        var second: Date
        var number: Int
    }
}

/// Finds copies whose capture time a backup moved by a time zone.
///
/// A computer or service that reads a photo's local time as another zone's stores it hours
/// off: `IMG_8306(2).JPG` came back from a 2022 import 16 hours after the original, Beijing
/// time read as Pacific. The same counter numbers then turn up twice, hours apart, which
/// reads as a second phone on the same counter, and it split the owner's own run so that a
/// whole 2017 trip was taken for someone else's photos.
///
/// Two copies of one photo keep its number, its place, and the fraction of its second, and
/// sit a whole number of quarter hours apart. Of the two, the one the counter's neighbors
/// do not surround is the shifted one. A backup shifts a whole trip the same way, and the
/// Google Photos move misread single photos alike, so every photo from that trip is tried
/// with the same shift too, and is a shifted one when the shift clearly puts it among its
/// neighbors.
///
/// Measured on the 381,000-item library (Dec 2026): the Nov 22–26, 2017 trip went from 267
/// to 1,061 photos used; photos used that disagree with the owner's own recorded track fell
/// from 1,832 to 1,752.
enum ShiftedCopies {
    /// Time zones span 26 hours.
    static let maximumShift: TimeInterval = 26 * 60 * 60
    static let step: TimeInterval = 15 * 60
    /// Numbers either side whose times say where on the clock a number belongs. Wide, because
    /// a backup may hold a long burst of shifted copies whose originals were deleted.
    static let neighborReach = 50
    static let supportWindow: TimeInterval = 3 * 60 * 60
    /// A known shift is tried on photos taken this close to it.
    static let tripReach: TimeInterval = 2 * 24 * 60 * 60
    /// Neighbors a photo's shifted time needs before the shift is believed.
    static let minimumSupport = 4
    static let samePlace: CLLocationDistance = 250

    static func key(_ date: Date, _ number: Int) -> Int64 {
        Int64((date.timeIntervalSinceReferenceDate * 1_000).rounded()) &* 10_000 &+ Int64(number)
    }

    static func find(in entries: [LibraryRollEntry]) -> Set<Int64> {
        struct Item {
            var time: TimeInterval
            var number: Int
            var isLive: Bool
            var place: PhotoPlace?
        }
        let items = entries.compactMap { entry -> Item? in
            guard let number = entry.number else { return nil }
            return Item(
                time: entry.capturedAt.timeIntervalSinceReferenceDate,
                number: number,
                isLive: entry.wasAddedWhenTaken,
                place: entry.place
            )
        }
        var byNumber: [Int: [Int]] = [:]
        for index in items.indices {
            byNumber[items[index].number, default: []].append(index)
        }
        for number in byNumber.keys {
            byNumber[number]?.sort { items[$0].time < items[$1].time }
        }

        func times(excluding left: Set<Int>) -> [Int: [TimeInterval]] {
            byNumber.mapValues { $0.filter { !left.contains($0) }.map { items[$0].time } }
        }
        /// Neighboring numbers used around `time`, each counted once however many copies it has.
        /// The window stays under half the shift being judged, so the two times never share it.
        func support(_ number: Int, at time: TimeInterval, shift: TimeInterval, in times: [Int: [TimeInterval]]) -> Int {
            let window = min(supportWindow, abs(shift) / 2 - 1)
            var count = 0
            for distance in 1...neighborReach {
                for other in [(number + distance) % 10_000, (number - distance + 10_000) % 10_000] {
                    guard let list = times[other] else { continue }
                    let first = list.partitioningIndex { $0 >= time - window }
                    if first < list.count, list[first] <= time + window { count += 1 }
                }
            }
            return count
        }

        // Copies of one photo: a whole number of quarter hours apart, at the same place.
        var pairs: [(Int, Int)] = []
        var paired = Set<Int>()
        for list in byNumber.values where list.count > 1 {
            for (position, first) in list.enumerated() {
                for second in list[(position + 1)...] {
                    let gap = items[second].time - items[first].time
                    if gap > maximumShift + 1 { break }
                    guard gap >= step - 0.01 else { continue }
                    let steps = gap / step
                    guard abs(steps - steps.rounded()) * step < 0.01 else { continue }
                    if let place = items[first].place, let other = items[second].place,
                       place.conflicts(with: other, seconds: 0, speed: 0, slack: samePlace) {
                        continue
                    }
                    pairs.append((first, second))
                    paired.insert(first)
                    paired.insert(second)
                }
            }
        }

        let all = times(excluding: [])
        var shifted = Set<Int>()
        var evidence: [(time: TimeInterval, shift: TimeInterval)] = []
        for (first, second) in pairs {
            let number = items[first].number
            let gap = items[second].time - items[first].time
            let a = support(number, at: items[first].time, shift: gap, in: all)
            let b = support(number, at: items[second].time, shift: gap, in: all)
            guard a != b else { continue }
            let (wrong, right) = a < b ? (first, second) : (second, first)
            // A photo added the moment it was taken has its true time.
            guard !items[wrong].isLive else { continue }
            shifted.insert(wrong)
            evidence.append((items[wrong].time, items[wrong].time - items[right].time))
        }
        evidence.sort { $0.time < $1.time }

        // Other photos from that trip with no copy to compare with: the same backup shifted
        // them too, and a service that misread some times misread others alike. Each counts as
        // shifted only when the shift clearly puts it among its neighbors and its own time
        // clearly does not, so a lone photo after a busy evening keeps its time.
        let remaining = times(excluding: shifted)
        for index in items.indices where !items[index].isLive && !paired.contains(index) {
            let item = items[index]
            let from = evidence.partitioningIndex { $0.time >= item.time - tripReach }
            let through = evidence.partitioningIndex { $0.time > item.time + tripReach }
            guard from < through else { continue }
            for shift in Set(evidence[from..<through].map(\.shift)) {
                let here = support(item.number, at: item.time, shift: shift, in: remaining)
                let there = support(item.number, at: item.time - shift, shift: shift, in: remaining)
                if there >= minimumSupport, there > here * 3 {
                    shifted.insert(index)
                    break
                }
            }
        }

        return Set(shifted.map { key(Date(timeIntervalSinceReferenceDate: items[$0].time), items[$0].number) })
    }
}

/// Leaves out photos that say the owner was somewhere they could not have been.
///
/// The counter lets a few strays through, a backup can hold a photo with a wrong place or
/// time, and a phone that has just woken stamps a photo with where it last was. A photo
/// whose own fix is vague is dropped. So is one that could only be true if the owner had
/// outrun a car, or over a longer time an airliner, between it and a more trusted photo,
/// and one that disagrees in that way with both its neighbors.
enum PhotoTrailFilter {
    /// A vaguer fix names a neighborhood, and is the one most often out of date.
    static let maximumAccuracy: CLLocationDistance = 100
    static let roadSpeed: Double = 40
    /// Faster than an airliner, so a real flight is never the reason.
    static let airSpeed: Double = 280
    /// Nobody boards, flies, and lands within this time.
    static let shortestFlight: TimeInterval = 30 * 60
    /// A photo says nothing about a trusted one from further away in time than this.
    static let reach: TimeInterval = 6 * 60 * 60

    /// `photos` without the vague and the impossible ones, in the order given, oldest first.
    static func possible(_ photos: [PhotoAssetDescriptor]) -> [PhotoAssetDescriptor] {
        var dropped = Set(
            photos.filter { ($0.horizontalAccuracy ?? 0) > maximumAccuracy }.map(\.localIdentifier)
        )
        for trust in [PhotoOrigin.camera.trust, PhotoOrigin.archive.trust, PhotoOrigin.presumed.trust] {
            let trusted = photos.filter { $0.origin.trust > trust && !dropped.contains($0.localIdentifier) }
            for photo in photos where photo.origin.trust == trust {
                let next = trusted.partitioningIndex { $0.capturedAt >= photo.capturedAt }
                for index in [next - 1, next] where trusted.indices.contains(index) {
                    let other = trusted[index]
                    if abs(other.capturedAt.timeIntervalSince(photo.capturedAt)) <= reach, conflict(photo, other) {
                        dropped.insert(photo.localIdentifier)
                    }
                }
            }

            var peers = photos.filter { $0.origin.trust == trust && !dropped.contains($0.localIdentifier) }
            for _ in 0..<3 where peers.count > 2 {
                let outliers = Set(
                    peers.indices.dropFirst().dropLast()
                        .filter { conflict(peers[$0 - 1], peers[$0]) && conflict(peers[$0], peers[$0 + 1]) }
                        .map { peers[$0].localIdentifier }
                )
                if outliers.isEmpty { break }
                dropped.formUnion(outliers)
                peers.removeAll { outliers.contains($0.localIdentifier) }
            }
        }
        return photos.filter { !dropped.contains($0.localIdentifier) }
    }

    private static func conflict(_ first: PhotoAssetDescriptor, _ second: PhotoAssetDescriptor) -> Bool {
        guard let place = first.place, let other = second.place else { return false }
        let seconds = abs(second.capturedAt.timeIntervalSince(first.capturedAt))
        return place.conflicts(
            with: other,
            seconds: seconds,
            speed: seconds < shortestFlight ? roadSpeed : airSpeed,
            slack: 1_000
        )
    }
}

/// What one look asked PhotoKit for.
struct RecentPhotoRead: Sendable {
    /// Photos with a place, oldest first.
    var photos: [PhotoAssetDescriptor]
    /// Everything taken since `start`, for the ledger.
    var roll: [String: LibraryRollEntry]
    var start: Date
    /// The library's change token from just before it was asked.
    var token: Data?
}

/// The weeks of library that say whose a new photo is, kept from one look to the next.
///
/// PhotoKit can list what was added and removed since the look before, so a look that has
/// read the last few days needs no second question about the weeks around them, except
/// once a week. A question takes about ten seconds on a library of 381,000, however much it
/// covers (Dec 2026).
struct RecentLibraryRoll: Codable, Equatable, Sendable {
    /// Read afresh each time: a new photo's details can settle a while after it was added.
    static let freshReach: TimeInterval = 7 * 24 * 60 * 60
    static let maximumAge: TimeInterval = 7 * 24 * 60 * 60
    /// An import of more than this is cheaper to read with everything else.
    static let maximumInserts = 2_000

    /// Covers everything taken from here on.
    var start: Date
    var readInFullAt: Date
    /// PhotoKit's change token, archived, from just before the last read.
    var token: Data
    var entries: [String: LibraryRollEntry]

    /// Whether adding the changes to this gives all of the library since `start`.
    func covers(from start: Date, now: Date) -> Bool {
        self.start <= start && readInFullAt <= now
    }

    func isDueInFull(now: Date) -> Bool {
        now.timeIntervalSince(readInFullAt) > Self.maximumAge
    }

    /// - Parameters:
    ///   - inserted: Items added to the library since `token`, whenever they were taken.
    ///   - recent: Every item taken since `recentStart`.
    mutating func update(
        from start: Date,
        inserted: [String: LibraryRollEntry],
        deleted: Set<String>,
        recent: [String: LibraryRollEntry],
        since recentStart: Date,
        token: Data
    ) {
        entries = entries.filter { id, entry in
            entry.capturedAt >= start && entry.capturedAt < recentStart && !deleted.contains(id)
        }
        for (id, entry) in inserted where entry.capturedAt >= start && entry.capturedAt < recentStart {
            entries[id] = entry
        }
        entries.merge(recent) { _, new in new }
        self.start = start
        self.token = token
    }

    /// Oldest first, as PhotoKit hands them out.
    var inOrder: [LibraryRollEntry] {
        entries.sorted { ($0.value.capturedAt, $0.key) < ($1.value.capturedAt, $1.key) }.map(\.value)
    }

    private static var file: URL {
        URL.cachesDirectory.appending(path: "RecentPhotos/roll-1.plist")
    }

    static func load(from file: URL = file) -> RecentLibraryRoll? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? PropertyListDecoder().decode(RecentLibraryRoll.self, from: data)
    }

    func save(to file: URL = file) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(self) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Keeps the ledger while an import is under way, and the pieces of the library it is being
/// made from, so carrying on after Moves was closed does not read the whole library again.
/// A cache: losing it costs only that reading.
struct PhotoOriginLedgerCache: Sendable {
    var directory: URL

    static var standard: PhotoOriginLedgerCache {
        PhotoOriginLedgerCache(
            directory: URL.cachesDirectory.appending(path: "PhotoHistory", directoryHint: .isDirectory)
        )
    }

    /// The name carries the rules the ledger was made by; a new set of rules starts over.
    private func folder(for job: UUID) -> URL {
        directory.appending(path: "origins-2-\(job.uuidString)", directoryHint: .isDirectory)
    }

    func load(for job: UUID) -> PhotoOriginLedger? {
        read(PhotoOriginLedger.self, from: folder(for: job).appending(path: "ledger.json"))
    }

    /// Also lets go of the pieces, which the ledger replaces.
    func save(_ ledger: PhotoOriginLedger, for job: UUID) {
        clear()
        write(ledger, to: folder(for: job).appending(path: "ledger.json"))
    }

    func loadPiece(_ index: Int, for job: UUID) -> [LibraryRollEntry]? {
        read([LibraryRollEntry].self, from: folder(for: job).appending(path: "piece-\(index).json"))
    }

    func hasPiece(_ index: Int, for job: UUID) -> Bool {
        FileManager.default.fileExists(atPath: folder(for: job).appending(path: "piece-\(index).json").path)
    }

    func savePiece(_ entries: [LibraryRollEntry], index: Int, for job: UUID) {
        write(entries, to: folder(for: job).appending(path: "piece-\(index).json"))
    }

    func clear() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func read<T: Decodable>(_ type: T.Type, from file: URL) -> T? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write(_ value: some Encodable, to file: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        // Readable while the phone is locked, which is when much of an import runs.
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
