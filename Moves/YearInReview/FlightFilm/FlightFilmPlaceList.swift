import CoreGraphics
import Foundation

/// Where each name of the growing list of places sits, for every landing of the year.
///
/// The arrangement after each landing is worked out once. In between, a name moves from its
/// old spot to the new one, so a city added under an earlier country pushes the rest down
/// instead of making them jump. The type keeps one size for the whole video.
struct FlightFilmPlaceList {
    typealias Listing = FlightFilmPlan.Listing

    struct Spot: Equatable {
        /// Index in `FlightFilmPlan.listings`, or `more` for the line that says how many left.
        var id: Int
        var text: String
        var x: Double
        /// Top of the row.
        var y: Double
        /// The column or line: a name that changes it fades across instead of sliding.
        var band: Int
        /// A dot goes before it (names in a line).
        var hasDot = false
    }

    struct Arrangement: Equatable {
        var time: Double
        var spots: [Spot]
        /// Names that made room for newer ones.
        var left: Int
        var frame: CGRect
    }

    /// A name to draw now.
    struct Mark: Equatable {
        var spot: Spot
        var opacity: Double
        /// 1 as it comes in, 0 once it has settled.
        var isNew: Double
    }

    /// Text, whether it is bold, and its size, to its width.
    typealias Measure = (String, Bool, Double) -> Double

    static let more = -1
    /// Smaller only when the names need it.
    private static let sizes = [1, 0.92, 0.84]
    private static let columnGap = 30.0

    let listings: [Listing]
    let arrangements: [Arrangement]
    let size: Double
    let isAtBottom: Bool
    let hasFlags: Bool
    var rowHeight: Double { size * Self.rowRatio }

    private static let rowRatio = 1.36
    private static let flagRatio = 1.42

    /// How tall the lines above the numbers can get, which "Route by route" keeps clear.
    static func tallestLines(_ options: FlightFilmOptions) -> Double {
        guard options.placeList != .none else { return 0 }
        return Double(mostLines(options)) * base(.make(options.shape)) * rowRatio
    }

    private static func base(_ layout: FlightFilmLayout) -> Double { 34 * max(layout.wordsScale, 0.8) }

    private static func mostLines(_ options: FlightFilmOptions) -> Int {
        // A square picture has the least room above the numbers.
        let most = options.shape == .square ? 3 : 4
        return options.layout == .routes && options.shape != .story ? most - 1 : most
    }

    /// Nil when there is no list. `floor` is where the numbers begin, `ceiling` where the
    /// words above end, if there are any.
    ///
    /// Route by route, the left side of a tall picture belongs to the route: there the names
    /// are always in lines above the numbers, centered like them. In a wide one they are
    /// under the headline, beside the globe.
    init?(plan: FlightFilmPlan, floor: Double, ceiling: Double? = nil, moreText: @escaping (Int) -> String, measure: @escaping Measure) {
        let listings = plan.listings
        guard !listings.isEmpty else { return nil }
        let options = plan.options
        let layout = plan.layout
        let base = Self.base(layout)
        let isCentered = options.layout == .routes && !layout.wordsAtSide
        let maker = Maker(
            listings: listings, isGrouped: options.placeList == .both, hasFlags: options.showsFlags,
            left: FlightFilmLayout.margin, measure: measure, moreText: moreText)
        self.listings = listings
        hasFlags = options.showsFlags
        isAtBottom = options.layout == .routes ? isCentered : options.placeListSpot == .bottom

        // One arrangement for each moment something lands.
        var counts: [(time: Double, count: Int)] = []
        for (index, listing) in listings.enumerated() {
            if counts.last?.time == listing.time { counts[counts.count - 1].count = index + 1 } else { counts.append((listing.time, index + 1)) }
        }
        let all = Array(listings.indices)

        if isAtBottom {
            let width = layout.wordsWidth
            let most = Self.mostLines(options)
            func lines(_ size: Double) -> Maker.Room { Maker.Room(size: base * size, top: floor, extent: width, bands: most, isCentered: isCentered) }
            let room = Self.sizes.map(lines).first { maker.flow(all, left: 0, $0) != nil } ?? lines(Self.sizes[Self.sizes.count - 1])
            size = room.size
            arrangements = counts.map { maker.arrange($0.count, at: $0.time) { maker.flow($0, left: $1, room) } }
        } else {
            let top = ceiling ?? max(layout.labelTop, 72)
            let bottom = layout.wordsAtSide ? floor - 50 : ceiling != nil ? floor : top + (min(floor, layout.wordsTop) - top) * 0.82
            func columns(_ size: Double, _ count: Int) -> Maker.Room { Maker.Room(size: base * size, top: top, extent: bottom - top, bands: count) }
            let smallest = Self.sizes[Self.sizes.count - 1]
            let rooms = Self.sizes.map { columns($0, 1) } + [columns(smallest, 2)]
            let widest = layout.wordsAtSide ? layout.wordsWidth : layout.width * 0.56
            func widths(_ room: Maker.Room) -> Double { room.bands == 1 ? widest * 0.76 : (widest - Self.columnGap) / 2 }
            let room = rooms.first { maker.stack(all, left: 0, $0, widest: widths($0)) != nil } ?? rooms[rooms.count - 1]
            size = room.size
            arrangements = counts.map { maker.arrange($0.count, at: $0.time) { maker.stack($0, left: $1, room, widest: widths(room)) } }
        }
    }

    // MARK: Reading a moment

    /// The arrangement in force, the one before it, and how far the change between them is.
    private func change(at time: Double) -> (from: Arrangement, to: Arrangement, part: Double, age: Double) {
        let index = max((arrangements.firstIndex { $0.time > time } ?? arrangements.count) - 1, 0)
        let to = arrangements[index]
        guard index > 0 else { return (to, to, 1, .infinity) }
        // In a fast video the next name may be here before the last has settled.
        let next = index + 1 < arrangements.count ? arrangements[index + 1].time : .infinity
        let length = min(0.5, (next - to.time) * 0.9)
        return (arrangements[index - 1], to, FlightFilmMath.clamp((time - to.time) / max(length, 0.001)), time - to.time)
    }

    func marks(at time: Double) -> [Mark] {
        typealias M = FlightFilmMath
        let (from, to, part, age) = change(at: time)
        // One thing after another, or names slide through each other: some leave, the rest
        // close up, then the new one comes in. With nothing to clear, it comes at once.
        let isCrowded = from.spots.contains { old in !to.spots.contains { $0.id == old.id && $0.x == old.x && $0.y == old.y && $0.band == old.band } }
        let leaving = 1 - M.step(0, 0.35, part)
        let moving = M.step(0.2, 0.7, part)
        let entering = isCrowded ? M.step(0.6, 1, part) : M.step(0, 0.8, part)
        guard part < 1 else {
            let isNew = 1 - FlightFilmMath.step(0.5, 1.5, age)
            let earlier = Set(from.spots.map(\.id))
            return to.spots.map { Mark(spot: $0, opacity: 1, isNew: earlier.contains($0.id) || $0.id == Self.more ? 0 : isNew) }
        }
        let before = Dictionary(uniqueKeysWithValues: from.spots.map { ($0.id, $0) })
        var marks: [Mark] = []
        for spot in to.spots {
            guard let old = before[spot.id] else {
                var new = spot
                if !isAtBottom { new.x -= 14 * (1 - entering) }
                marks.append(Mark(spot: new, opacity: entering, isNew: spot.id == Self.more ? 0 : 1))
                continue
            }
            if old.band == spot.band {
                var moved = spot
                moved.x = M.mix(old.x, spot.x, moving)
                moved.y = M.mix(old.y, spot.y, moving)
                marks.append(Mark(spot: moved, opacity: 1, isNew: 0))
            } else {
                marks.append(Mark(spot: old, opacity: leaving, isNew: 0))
                marks.append(Mark(spot: spot, opacity: entering, isNew: 0))
            }
        }
        let kept = Set(to.spots.map(\.id))
        for spot in from.spots where !kept.contains(spot.id) { marks.append(Mark(spot: spot, opacity: leaving, isNew: 0)) }
        return marks
    }

    /// What the names cover now.
    func frame(at time: Double) -> CGRect {
        let (from, to, part, _) = change(at: time)
        let moving = FlightFilmMath.step(0, 0.7, part)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { FlightFilmMath.mix(a, b, moving) }
        return CGRect(x: to.frame.minX, y: mix(from.frame.minY, to.frame.minY),
                      width: mix(from.frame.width, to.frame.width), height: mix(from.frame.height, to.frame.height))
    }

    /// Room for the flag before a country's name.
    var flagWidth: Double { size * Self.flagRatio }

    // MARK: Arranging

    private struct Maker {
        /// The space names may take: columns one below the other's top, or lines that end at `top`.
        struct Room {
            var size: Double
            var top: Double
            /// The columns' height, or the lines' width.
            var extent: Double
            var bands: Int
            /// Lines around the middle of `extent` instead of from its left end.
            var isCentered = false
        }

        var listings: [Listing]
        var isGrouped: Bool
        var hasFlags: Bool
        var left: Double
        var measure: Measure
        var moreText: (Int) -> String

        /// The first `count` names, without the oldest ones when they do not all fit.
        func arrange(_ count: Int, at time: Double, _ make: ([Int], Int) -> (spots: [Spot], frame: CGRect)?) -> Arrangement {
            for dropped in 0..<count {
                var shown = Array(dropped..<count)
                if isGrouped {
                    // A city is never without its country's name above it.
                    let codes = Set(shown.compactMap { listings[$0].countryCode })
                    shown = (0..<dropped).filter { listings[$0].kind == .country && codes.contains(listings[$0].countryCode ?? "") } + shown
                }
                let left = count - shown.count
                if let made = make(shown, left) { return Arrangement(time: time, spots: made.spots, left: left, frame: made.frame) }
            }
            return Arrangement(time: time, spots: [], left: count, frame: CGRect(x: left, y: 0, width: 0, height: 0))
        }

        /// Countries in the order they were reached, each with its cities.
        private func groups(_ shown: [Int]) -> [[Int]] {
            guard isGrouped else { return shown.map { [$0] } }
            var groups: [[Int]] = []
            var places: [String: Int] = [:]
            for index in shown {
                if let code = listings[index].countryCode {
                    if let place = places[code] {
                        groups[place].append(index)
                    } else {
                        places[code] = groups.count
                        groups.append([index])
                    }
                } else {
                    groups.append([index])
                }
            }
            return groups
        }

        private func isCountry(_ index: Int) -> Bool { listings[index].kind == .country }

        private func width(_ index: Int, _ text: String, _ size: Double) -> Double {
            measure(text, isCountry(index), size) + (hasFlags && isCountry(index) ? size * flagRatio : 0)
        }

        /// The name, cut short where it would run into the globe's middle.
        private func fitted(_ index: Int, _ size: Double, _ widest: Double) -> String {
            var text = listings[index].name
            guard width(index, text, size) > widest else { return text }
            while text.count > 4, width(index, text + "…", size) > widest { text.removeLast() }
            return text.trimmingCharacters(in: .whitespaces) + "…"
        }

        /// One name on a row, down the left side. Nil when they do not fit.
        func stack(_ shown: [Int], left gone: Int, _ room: Room, widest: Double) -> (spots: [Spot], frame: CGRect)? {
            let row = room.size * rowRatio
            let gap = isGrouped ? row * 0.32 : 0
            let indent = isGrouped ? (hasFlags ? room.size * flagRatio : room.size * 0.6) : 0
            var spots: [Spot] = []
            var column = 0
            var y = 0.0
            var x = left
            var columnWidth = 0.0
            var deepest = 0.0
            if gone > 0 {
                let text = moreText(gone)
                spots.append(Spot(id: more, text: text, x: x, y: room.top, band: 0))
                columnWidth = measure(text, false, room.size)
                y = row
            }
            func nextColumn() -> Bool {
                guard column + 1 < room.bands else { return false }
                column += 1
                x += columnWidth + columnGap
                columnWidth = 0
                y = 0
                return true
            }
            for group in groups(shown) {
                let height = Double(group.count) * row
                if y > 0, isGrouped { y += gap }
                // A country and its cities stay together when a column has room for them.
                if isGrouped, y > 0, y + height > room.extent, height <= room.extent || y + 2 * row > room.extent, !nextColumn() { return nil }
                for index in group {
                    if y + row > room.extent, !nextColumn() { return nil }
                    let inset = isGrouped && !isCountry(index) && listings[index].countryCode != nil ? indent : 0
                    let text = fitted(index, room.size, widest - inset)
                    spots.append(Spot(id: index, text: text, x: x + inset, y: room.top + y, band: column))
                    columnWidth = max(columnWidth, inset + width(index, text, room.size))
                    y += row
                    deepest = max(deepest, y)
                }
            }
            return (spots, CGRect(x: left, y: room.top, width: x + columnWidth - left, height: max(deepest, y)))
        }

        /// Names one after another in lines, the last line just above the numbers.
        func flow(_ shown: [Int], left gone: Int, _ room: Room) -> (spots: [Spot], frame: CGRect)? {
            let row = room.size * rowRatio
            let space = room.size * 0.34
            let dot = room.size * 0.62
            var spots: [Spot] = []
            var line = 0
            var x = 0.0
            var longest = 0.0
            var ends = [0.0]
            if gone > 0 {
                let text = moreText(gone)
                spots.append(Spot(id: more, text: text, x: left, y: 0, band: 0))
                x = measure(text, false, room.size)
                longest = x
                ends[0] = x
            }
            for group in groups(shown) {
                // "Portugal Lisbon, Porto": the country's name leads its cities.
                let texts = group.enumerated().map { place, index in
                    fitted(index, room.size, room.extent * 0.6) + (isGrouped && !isCountry(index) && place + 1 < group.count ? "," : "")
                }
                let widths = zip(group, texts).map { width($0, $1, room.size) }
                for (place, index) in group.enumerated() {
                    let text = texts[place]
                    let wide = widths[place]
                    let before = x == 0 ? 0 : place == 0 ? space * 2 + dot : space
                    // A country does not end a line its first city has no room on.
                    let needed = place == 0 && group.count > 1 ? wide + space + widths[1] : wide
                    if x + before + needed > room.extent, x > 0 {
                        line += 1
                        guard line < room.bands else { return nil }
                        ends.append(0)
                        x = 0
                    }
                    let start = x == 0 ? 0 : x + before
                    spots.append(Spot(id: index, text: text, x: left + start, y: Double(line) * row, band: line, hasDot: x > 0 && place == 0))
                    x = start + wide
                    longest = max(longest, x)
                    ends[line] = x
                }
            }
            let height = Double(line + 1) * row
            for index in spots.indices {
                spots[index].y += room.top - height
                if room.isCentered { spots[index].x += (room.extent - ends[spots[index].band]) / 2 }
            }
            let start = room.isCentered ? left + (room.extent - longest) / 2 : left
            return (spots, CGRect(x: start, y: room.top - height, width: longest, height: height))
        }
    }
}
