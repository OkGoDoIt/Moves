import SwiftUI

/// Chapter 3: every city that counted. Maps of the regions with a dot per city sized by
/// the time spent there, then one painted dot per city.
struct YearReviewCitiesFrame: View {
    var context: YearReviewStoryContext

    private var stats: YearReviewStats { context.stats }

    var body: some View {
        let model = YearReviewCitiesModel(stats: stats)
        return YearReviewScrapbookPage {
            header(model)
            if model.isEmpty {
                empty(model)
            } else {
                insets(model)
                // Each city in the lists carries its country's flag, so no legend.
                grids(model)
                footer(model)
            }
        }
    }

    // MARK: Header

    private func header(_ model: YearReviewCitiesModel) -> some View {
        // The word sits right of the number, however many digits it has.
        let numberWidth = CGFloat(model.total.count) * 124
        let wordX = min(56 + numberWidth + 96, 620)
        return ZStack(alignment: .topLeading) {
            YearReviewTape(tint: .pink, width: 270, height: 66)
                .at(70, 92, rotate: -3)
            YearReviewLine.caps(YearReviewCopyKey.chapter.text(["number": "03"]), 40, tracking: 3)
                .frame(height: 50)
                .at(96, 100, rotate: -3)
            YearReviewLine(text: model.total, font: YearReviewFont.number(300), color: YearReviewPalette.inkColor,
                           lineHeight: 270, width: min(numberWidth + 30, 540), alignment: .leading, tracking: -6)
                .at(56, 150, rotate: -3)
            BrushStroke(seed: 4)
                .fill(Color(yearReviewHex: YearReviewPalette.highlighter, opacity: 0.75))
                .frame(width: 330, height: 120)
                .at(wordX - 20, 196, rotate: -3)
            YearReviewLine.marker(model.titleWord, 120, lineHeight: 0.9, width: 1040 - wordX)
                .at(wordX, 200, rotate: -3)
            YearReviewLine.hand(model.subtitle, 46, color: YearReviewPalette.softInkColor, width: 1040 - wordX - 10)
                .at(wordX + 10, 322, rotate: -3)
        }
    }

    // MARK: Nothing to show

    private func empty(_ model: YearReviewCitiesModel) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewCard(edge: .torn)
                .frame(width: 900, height: 640)
                .at(90, 620, rotate: -1.5)
            YearReviewTape(tint: .kraft, width: 170)
                .at(455, 598, rotate: -5)
            YearReviewDoodle(kind: .suitcase, width: 240)
                .at(420, 690, rotate: -3)
            Text(model.emptyTitle)
                .font(YearReviewFont.hand(64))
                .foregroundStyle(YearReviewPalette.inkColor)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .frame(width: 760, height: 190)
                .at(160, 950, rotate: -1.5)
            Text(model.emptyNote)
                .font(YearReviewFont.hand(40))
                .foregroundStyle(YearReviewPalette.fadedInkColor)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .frame(width: 720, height: 100)
                .at(180, 1140, rotate: -1.5)
        }
    }

    // MARK: Maps

    @ViewBuilder
    private func insets(_ model: YearReviewCitiesModel) -> some View {
        if model.groups.count >= 2 {
            YearReviewCityInset(context: context, title: model.groups[0].mapTitle, titleHex: model.groups[0].hex,
                                cities: model.groups[0].mapCities, size: CGSize(width: 486, height: 610), seed: 9)
                .at(34, 470, rotate: -2.5)
            YearReviewTape(tint: .kraft, width: 160)
                .at(180, 446, rotate: -6)
            YearReviewCityInset(context: context, title: model.groups[1].mapTitle, titleHex: model.groups[1].hex,
                                cities: model.groups[1].mapCities, size: CGSize(width: 486, height: 610), seed: 4)
                .at(560, 500, rotate: 2)
            YearReviewTape(tint: .mint, width: 160)
                .at(720, 476, rotate: 5)
        } else if let group = model.groups.first {
            YearReviewCityInset(context: context, title: group.mapTitle, titleHex: group.hex,
                                cities: group.mapCities, size: CGSize(width: 1010, height: 620), seed: 9)
                .at(35, 476, rotate: -1.2)
            YearReviewTape(tint: .kraft, width: 170)
                .at(455, 452, rotate: -5)
        }
    }

    // MARK: Dot grids

    @ViewBuilder
    private func grids(_ model: YearReviewCitiesModel) -> some View {
        if model.groups.count >= 2 {
            gridHeading(model.groups[0], width: 460)
                .at(60, 1150, rotate: -1)
            YearReviewCityList(cities: model.groups[0].gridCities, context: context, width: 448, height: 500)
                .at(66, 1262, rotate: -0.6)
            gridHeading(model.groups[1], width: 460)
                .at(580, 1150, rotate: 1)
            YearReviewCityList(cities: model.groups[1].gridCities, context: context, width: 448, height: 500)
                .at(584, 1262, rotate: 0.6)
        } else if let group = model.groups.first {
            gridHeading(group, width: 940)
                .at(60, 1150, rotate: -1)
            YearReviewCityList(cities: group.gridCities, context: context, width: 960, height: 500)
                .at(66, 1262, rotate: -0.5)
        }
    }

    private func gridHeading(_ group: YearReviewCitiesModel.Group, width: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            YearReviewLine.number(group.count, 96, color: Color(yearReviewHex: group.hex))
            Text(group.heading)
                .font(YearReviewFont.hand(46))
                .foregroundStyle(YearReviewPalette.inkColor)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(width: width, height: 96, alignment: .leading)
    }

    // MARK: Legend and footer

    private func legend(_ model: YearReviewCitiesModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(model.legendRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 26) {
                    ForEach(row) { item in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color(yearReviewHex: item.hex))
                                .frame(width: 22, height: 22)
                            Text(item.text)
                                .font(YearReviewFont.hand(34))
                                .foregroundStyle(YearReviewPalette.softInkColor)
                                .lineLimit(1)
                        }
                        .fixedSize()
                    }
                }
                .frame(height: 42)
            }
        }
        .frame(width: 960, alignment: .leading)
        .minimumScaleFactor(0.7)
        .at(60, 1676)
    }

    private func footer(_ model: YearReviewCitiesModel) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewRoughLine(seed: 3)
                .stroke(YearReviewPalette.inkColor.opacity(0.4), lineWidth: 2)
                .frame(width: 960, height: 4)
                .at(60, 1778)
            YearReviewLine.hand(model.footer, 48, width: 940, alignment: .center)
                .frame(width: 960)
                .at(60, 1806, rotate: -1)
        }
    }
}

/// A map pinned to the page: one region, its countries tinted, a dot per city sized by
/// the days spent there, and names for the biggest that fit without touching.
struct YearReviewCityInset: View {
    var context: YearReviewStoryContext
    var title: String
    var titleHex: UInt32
    var cities: [YearReviewStats.City]
    var size: CGSize
    var seed: UInt32

    private static let border: CGFloat = 14
    private static let labelBand: CGFloat = 96
    private static let labelSize: CGFloat = 32

    private var mapSize: CGSize {
        CGSize(width: size.width - Self.border * 2, height: size.height - Self.border - Self.labelBand)
    }

    private var window: YearReviewMapWindow {
        YearReviewMapWindow.fitting(
            cities.map { ($0.latitude, $0.longitude) },
            aspect: Double(mapSize.width / mapSize.height),
            minimumSpan: 22,
            padding: 1.5,
            maximumSpan: 150 * Double(mapSize.width / mapSize.height)
        )
    }

    var body: some View {
        let window = self.window
        let marks = Self.marks(for: cities, window: window, mapSize: mapSize, stats: context.stats)
        return ZStack(alignment: .topLeading) {
            RoughRectangle(seed: seed)
                .fill(Color(yearReviewHex: YearReviewPalette.photoPaper))
                .shadow(color: YearReviewPalette.shadowColor(0.25), radius: 14, x: 0, y: 16)
                .frame(width: size.width, height: size.height)
            ZStack(alignment: .topLeading) {
                Color(yearReviewHex: YearReviewPalette.insetSea)
                if let world = context.world {
                    land(world, window)
                }
                dots(marks)
                labels(marks)
            }
            .frame(width: mapSize.width, height: mapSize.height, alignment: .topLeading)
            .clipped()
            .at(Self.border, Self.border)
            YearReviewLine.marker(title, 44, color: Color(yearReviewHex: titleHex), width: size.width - 60, alignment: .center)
                .at(30, size.height - 74)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    // MARK: Land

    @ViewBuilder
    private func land(_ world: YearReviewWorld, _ window: YearReviewMapWindow) -> some View {
        let visited = context.stats.countries.map(\.id)
        let detail: YearReviewWorld.Detail = window.longitudeSpan < 120 ? .fine : .coarse
        Group {
            YearReviewWash(shape: YearReviewLandShape(world: world, window: window, detail: detail, except: Set(visited)),
                           hex: YearReviewPalette.insetLand, fine: true, edge: 1.5)
            ForEach(visited, id: \.self) { code in
                YearReviewWash(shape: YearReviewLandShape(world: world, window: window, detail: detail, only: [code]),
                               hex: context.countryHex(code), fine: true, edge: 1.5, opacity: 0.42)
            }
        }
        .frame(width: mapSize.width, height: mapSize.height)
    }

    // MARK: Dots and labels

    struct Mark: Identifiable {
        var id: String
        var center: CGPoint
        var radius: CGFloat
        var hex: UInt32
        var label: String
        /// Center of the label when one was placed.
        var labelCenter: CGPoint?
        var labelSize: CGSize
    }

    static func marks(for cities: [YearReviewStats.City], window: YearReviewMapWindow, mapSize: CGSize,
                      stats: YearReviewStats) -> [Mark] {
        let rect = CGRect(origin: .zero, size: mapSize)
        let ranked = cities.sorted { $0.hours > $1.hours }
        var marks: [Mark] = ranked.enumerated().map { index, city in
            // Modest, so a home city's neighbors still read as separate dots.
            let radius = min(6 + CGFloat(Double(max(city.days, 0)).squareRoot()) * 1.5, 28)
            // The city with the most time carries its days, as in the mockup ("Saigon 153").
            let label = index == 0
                ? YearReviewCopyKey.formatCityDays.text(["city": city.name, "days": YearReviewFormat.count(city.days)])
                : city.name
            return Mark(
                id: city.id,
                center: window.point(latitude: city.latitude, longitude: city.longitude, in: rect),
                radius: radius,
                hex: YearReviewPalette.countryColor(for: city.countryCode, in: stats),
                label: label,
                labelCenter: nil,
                labelSize: YearReviewLabelPlacer.estimatedSize(of: label, fontSize: labelSize)
            )
        }
        let requests = marks.prefix(9).map {
            YearReviewLabelPlacer.Request(id: $0.id, anchor: $0.center, radius: $0.radius, size: $0.labelSize)
        }
        let dotFrames = marks.map {
            CGRect(x: $0.center.x - $0.radius, y: $0.center.y - $0.radius, width: $0.radius * 2, height: $0.radius * 2)
        }
        let placed = YearReviewLabelPlacer.place(Array(requests), in: rect.insetBy(dx: 4, dy: 4), avoiding: dotFrames)
        for placement in placed {
            if let index = marks.firstIndex(where: { $0.id == placement.id }) {
                marks[index].labelCenter = placement.center
            }
        }
        return marks
    }

    private func dots(_ marks: [Mark]) -> some View {
        // Biggest first, so a small city is never hidden under a big neighbor.
        ForEach(marks) { mark in
            Circle()
                .fill(Color(yearReviewHex: mark.hex))
                .overlay(Circle().stroke(Color.white, lineWidth: 2.5))
                .frame(width: mark.radius * 2, height: mark.radius * 2)
                .at(mark.center.x - mark.radius, mark.center.y - mark.radius)
        }
    }

    private func labels(_ marks: [Mark]) -> some View {
        ForEach(marks.filter { $0.labelCenter != nil }) { mark in
            label(mark)
        }
    }

    @ViewBuilder
    private func label(_ mark: Mark) -> some View {
        if let center = mark.labelCenter {
            let sea = Color(yearReviewHex: YearReviewPalette.insetSea)
            Text(mark.label)
                .font(YearReviewFont.hand(Self.labelSize))
                .foregroundStyle(YearReviewPalette.inkColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: mark.labelSize.width, height: mark.labelSize.height)
                // A halo of sea color keeps the words readable over coastlines.
                .shadow(color: sea, radius: 1.5)
                .shadow(color: sea, radius: 1.5)
                .shadow(color: sea, radius: 3)
                .at(center.x - mark.labelSize.width / 2, center.y - mark.labelSize.height / 2)
        }
    }
}

/// One painted dot per city, a country's dots together, as many across as it takes to
/// fit them all in the space.
struct YearReviewDotGrid: View {
    var cities: [YearReviewStats.City]
    var context: YearReviewStoryContext
    var width: CGFloat
    var height: CGFloat

    /// Up to this many, each dot carries its city's name: a short list says more named.
    static let namedLimit = 6

    var body: some View {
        let colors = Self.colors(cities, stats: context.stats)
        return ZStack(alignment: .topLeading) {
            if cities.count <= Self.namedLimit {
                named
            } else {
                ForEach(colors, id: \.self) { hex in
                    YearReviewWash(
                        shape: YearReviewDotsShape(cities: cities, hex: hex, stats: context.stats, width: width, height: height),
                        hex: hex, fine: true, edge: 2, opacity: 0.95)
                }
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }

    /// Bigger dots in rows, the city's name and days under each.
    private var named: some View {
        let columns = max(min(cities.count, Int(width / 150)), 1)
        let pitchX = width / CGFloat(columns)
        let rows = (cities.count + columns - 1) / columns
        let pitchY = min(height / CGFloat(max(rows, 1)), 150)
        let dot = min(pitchX * 0.5, pitchY * 0.5, 76)
        return ForEach(Array(cities.enumerated()), id: \.element.id) { index, city in
            let hex = YearReviewPalette.countryColor(for: city.countryCode, in: context.stats)
            let column = index % columns
            let row = index / columns
            let centerX = (CGFloat(column) + 0.5) * pitchX
            let top = CGFloat(row) * pitchY
            ZStack(alignment: .topLeading) {
                YearReviewWash(shape: YearReviewPaintedDot(seed: YearReviewRandom.seed(for: city.id)),
                               hex: hex, fine: true, edge: 2, opacity: 0.95)
                    .frame(width: dot, height: dot)
                    .at(centerX - dot / 2, top)
                YearReviewLine.hand(city.name, 30, color: YearReviewPalette.softInkColor,
                                    width: pitchX - 10, alignment: .center)
                    .at(centerX - (pitchX - 10) / 2, top + dot + 4)
            }
        }
    }

    static func colors(_ cities: [YearReviewStats.City], stats: YearReviewStats) -> [UInt32] {
        var seen: [UInt32] = []
        for city in cities {
            let hex = YearReviewPalette.countryColor(for: city.countryCode, in: stats)
            if !seen.contains(hex) { seen.append(hex) }
        }
        return seen
    }
}

/// How a list of cities fills a box: as few columns as fit them all at a readable size,
/// the biggest type that allows, and "+N more" in the last slot when even the smallest
/// type cannot fit them. Filled down each column first, most days at the top left.
struct YearReviewListLayout {
    var columns: Int
    var rows: Int
    var fontSize: CGFloat
    var rowHeight: CGFloat
    /// How many cities are shown; the rest go into "+N more".
    var shown: Int
    var hidden: Int

    var columnWidth: CGFloat = 0

    /// Type sizes to try, largest first, with the row height each needs.
    static let sizes: [(font: CGFloat, row: CGFloat)] = [(36, 46), (31, 40), (27, 35), (24, 31)]

    static func make(count: Int, width: CGFloat, height: CGFloat, minimumColumnWidth: CGFloat = 200) -> YearReviewListLayout {
        let maximumColumns = max(Int(width / minimumColumnWidth), 1)
        // Fewer columns first, since a narrow column shrinks long names; within that, the
        // biggest type that fits.
        for columns in 1...maximumColumns {
            for size in sizes {
                let rows = max(Int(height / size.row), 1)
                guard rows * columns >= count else { continue }
                let usedRows = max(Int((Double(count) / Double(columns)).rounded(.up)), 1)
                return YearReviewListLayout(columns: columns, rows: usedRows, fontSize: size.font, rowHeight: size.row,
                                            shown: count, hidden: 0, columnWidth: width / CGFloat(columns))
            }
        }
        let smallest = sizes[sizes.count - 1]
        let rows = max(Int(height / smallest.row), 1)
        let capacity = rows * maximumColumns
        let shown = max(capacity - 1, 0)
        return YearReviewListLayout(columns: maximumColumns, rows: rows, fontSize: smallest.font, rowHeight: smallest.row,
                                    shown: shown, hidden: count - shown, columnWidth: width / CGFloat(maximumColumns))
    }

    /// Top-left corner of the slot for the `index`th entry.
    func origin(_ index: Int) -> CGPoint {
        CGPoint(x: CGFloat(index / rows) * columnWidth, y: CGFloat(index % rows) * rowHeight)
    }
}

/// The cities of one region by name: a dab of the country's color, the name in hand, and
/// the days beside it, most days first.
struct YearReviewCityList: View {
    var cities: [YearReviewStats.City]
    var context: YearReviewStoryContext
    var width: CGFloat
    var height: CGFloat

    var body: some View {
        let layout = YearReviewListLayout.make(count: cities.count, width: width, height: height)
        let shown = Array(cities.prefix(layout.shown))
        let flagSize = layout.fontSize * 0.72
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: height)
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, city in
                let origin = layout.origin(index)
                HStack(alignment: .center, spacing: 10) {
                    Text(PlacesGeography.flagEmoji(forCountryCode: city.countryCode))
                        .font(.system(size: flagSize))
                        .fixedSize()
                    Text(city.name)
                        .font(YearReviewFont.hand(layout.fontSize))
                        .foregroundStyle(YearReviewPalette.inkColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    Spacer(minLength: 4)
                    Text(YearReviewCopyKey.citiesListDays.text(["days": YearReviewFormat.count(city.days)]))
                        .font(YearReviewFont.number(layout.fontSize * 0.82))
                        .foregroundStyle(YearReviewPalette.softInkColor)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(width: layout.columnWidth - 22, height: layout.rowHeight, alignment: .leading)
                .at(origin.x, origin.y)
            }
            if layout.hidden > 0 {
                let origin = layout.origin(layout.shown)
                Text(YearReviewCopyKey.citiesLegendMore.text(["count": YearReviewFormat.count(layout.hidden)]))
                    .font(YearReviewFont.hand(layout.fontSize))
                    .foregroundStyle(YearReviewPalette.fadedInkColor)
                    .frame(width: layout.columnWidth - 22, height: layout.rowHeight, alignment: .leading)
                    .at(origin.x + flagSize * 1.3 + 10, origin.y)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }
}

/// One hand-painted dot filling its rect: not quite round, turned a little.
struct YearReviewPaintedDot: Shape {
    var seed: UInt64

    func path(in rect: CGRect) -> Path {
        var random = YearReviewRandom(seed: seed)
        let radiusX = rect.width / 2 * CGFloat(random.range(0.88, 1.0))
        let radiusY = rect.height / 2 * CGFloat(random.range(0.84, 0.96))
        let turn = CGFloat(random.range(0, Double.pi))
        let ellipse = Path(ellipseIn: CGRect(x: -radiusX, y: -radiusY, width: radiusX * 2, height: radiusY * 2))
        let transform = CGAffineTransform(translationX: rect.midX, y: rect.midY).rotated(by: turn)
        return ellipse.applying(transform).yearReviewRough(frequency: 0.06, amplitude: 1.5, seed: 9, step: 5)
    }
}

/// Every dot of one color in a grid, as one shape, so a grid of a hundred cities costs a
/// handful of layers instead of a hundred.
struct YearReviewDotsShape: Shape {
    var cities: [YearReviewStats.City]
    var hex: UInt32
    var stats: YearReviewStats
    var width: CGFloat
    var height: CGFloat

    func path(in rect: CGRect) -> Path {
        var metrics = YearReviewCitiesModel.gridMetrics(count: cities.count, width: width, height: height)
        // Never much bigger than the mockup's dots, however few there are.
        if metrics.dot > 88 {
            metrics.dot = 88
            metrics.gap = 22
        }
        let pitch = metrics.dot + metrics.gap
        var path = Path()
        for (index, city) in cities.enumerated() {
            guard YearReviewPalette.countryColor(for: city.countryCode, in: stats) == hex else { continue }
            let column = index % metrics.columns
            let row = index / metrics.columns
            var random = YearReviewRandom(seed: YearReviewRandom.seed(for: city.id))
            // Hand-painted: no two quite round, none quite the same size.
            let radiusX = metrics.dot / 2 * CGFloat(random.range(0.85, 1.0))
            let radiusY = metrics.dot / 2 * CGFloat(random.range(0.81, 0.96))
            let turn = CGFloat(random.range(0, Double.pi))
            let center = CGPoint(
                x: rect.minX + CGFloat(column) * pitch + metrics.dot / 2,
                y: rect.minY + CGFloat(row) * pitch + metrics.dot / 2
            )
            let ellipse = Path(ellipseIn: CGRect(x: -radiusX, y: -radiusY, width: radiusX * 2, height: radiusY * 2))
            let transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: turn)
            path.addPath(ellipse.applying(transform).yearReviewRough(frequency: 0.06, amplitude: 1.5, seed: 9, step: 5))
        }
        return path
    }
}
