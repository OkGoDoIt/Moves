import SwiftUI

/// The dark variant: the year on one frame, drawn in light. Flights are glowing arcs
/// between their endpoints and cities are points of light; no recorded route is drawn.
struct YearReviewNeonOverviewFrame: View {
    var context: YearReviewStoryContext

    private var stats: YearReviewStats { context.stats }
    private var units: YearReviewUnits { context.units }

    private static let label = Color(yearReviewHex: YearReviewPalette.neonLabel)
    private static let text = Color(yearReviewHex: YearReviewPalette.neonText)

    var body: some View {
        ZStack(alignment: .topLeading) {
            background
            header
            YearReviewNeonMap(context: context)
                .at(0, 470)
            YearReviewNeonMonths(stats: stats, units: units)
                .at(40, 1010)
            statRows
            legend
        }
        .frame(width: YearReviewCanvasSize.width, height: YearReviewCanvasSize.height, alignment: .topLeading)
    }

    // MARK: Background and title

    private var background: some View {
        ZStack {
            Color(yearReviewHex: YearReviewPalette.neonNight)
            RadialGradient(
                colors: [Color(yearReviewHex: 0x2A0B3D), Color(yearReviewHex: 0x2A0B3D, opacity: 0)],
                center: UnitPoint(x: 0.15, y: 0.4), startRadius: 0, endRadius: 560)
            RadialGradient(
                colors: [Color(yearReviewHex: 0x06283D), Color(yearReviewHex: 0x06283D, opacity: 0)],
                center: UnitPoint(x: 0.9, y: 0.55), startRadius: 0, endRadius: 600)
            YearReviewNeonGrid()
                .stroke(Color(yearReviewHex: YearReviewPalette.neonCyan, opacity: 0.045), lineWidth: 1)
        }
        .frame(width: YearReviewCanvasSize.width, height: YearReviewCanvasSize.height)
    }

    private var header: some View {
        ZStack(alignment: .topLeading) {
            YearReviewLine(text: YearReviewCopyKey.neonKicker.text(["year": String(stats.year)]).uppercased(),
                           font: YearReviewFont.neon(26), color: Self.label, lineHeight: 34, width: 940, tracking: 4)
                .at(70, 90)
            VStack(alignment: .leading, spacing: 0) {
                glowTitle(YearReviewCopyKey.neonTitleLine1.text(), YearReviewPalette.neonCyan)
                glowTitle(YearReviewCopyKey.neonTitleLine2.text(), YearReviewPalette.neonPink)
            }
            .at(66, 140)
            YearReviewLine(
                text: (stats.storyHasFlights ? YearReviewCopyKey.neonSubtitleFlights : YearReviewCopyKey.neonSubtitlePlaces).text(),
                font: YearReviewFont.neon(30), color: Self.text, lineHeight: 40, width: 900)
                .at(70, 430)
        }
    }

    private func glowTitle(_ text: String, _ hex: UInt32) -> some View {
        YearReviewLine(text: text.uppercased(), font: YearReviewFont.neonBold(150), color: Color(yearReviewHex: hex),
                       lineHeight: 135, width: 960, tracking: -5)
            .yearReviewGlow(hex, strength: 1)
    }

    // MARK: Numbers

    @ViewBuilder private var statRows: some View {
        if stats.storyHasFlights {
            YearReviewNeonStatRow(
                number: YearReviewFormat.distance(stats.air.meters, units), hex: YearReviewPalette.neonPink,
                caption: YearReviewCopyKey.neonStatAir.text(["unit": units.short]), captionHex: 0xFFC3F2,
                note: YearReviewCopyKey.neonStatAloft.text(["duration": YearReviewFormat.duration(stats.air.seconds)]),
                noteHex: YearReviewPalette.neonLabel)
                .at(70, 1360)
        } else {
            YearReviewNeonStatRow(
                number: YearReviewFormat.count(stats.activeDays), hex: YearReviewPalette.neonPink,
                caption: YearReviewCopyKey.neonStatActiveCaptionOne.counted(stats.activeDays), captionHex: 0xFFC3F2,
                note: YearReviewCopyKey.neonStatStreak.text(["days": YearReviewFormat.count(stats.longestStreakDays)]),
                noteHex: YearReviewPalette.neonLabel)
                .at(70, 1360)
        }
        YearReviewNeonStatRow(
            number: YearReviewFormat.distance(stats.groundMeters, units), hex: YearReviewPalette.neonCyan,
            caption: YearReviewCopyKey.neonStatGround.text(["unit": units.short]), captionHex: 0xBFF8FF,
            note: stats.groundDeltaFraction.map { YearReviewFormat.signedPercent($0) } ?? "",
            noteHex: (stats.groundDeltaFraction ?? 0) < 0 ? YearReviewPalette.neonPink : YearReviewPalette.neonGreen)
            .at(70, 1510)
        YearReviewNeonStatRow(
            number: YearReviewFormat.count(stats.qualifyingCities.count), hex: YearReviewPalette.neonYellow,
            caption: citiesCaption, captionHex: 0xFFF2B0,
            note: stats.storyHasFlights
                ? YearReviewCopyKey.neonStatActiveDaysOne.counted(stats.activeDays, ["days": YearReviewFormat.count(stats.activeDays)])
                : "",
            noteHex: YearReviewPalette.neonLabel)
            .at(70, 1660)
    }

    private var citiesCaption: String {
        let countries = YearReviewCopyKey.coverCalloutCountriesOne.counted(
            stats.countries.count, ["count": YearReviewFormat.count(stats.countries.count)])
        return YearReviewCopyKey.neonStatCitiesOne.counted(stats.qualifyingCities.count, ["countries": countries])
    }

    // MARK: Legend

    private var legendItems: [(hex: UInt32, text: String)] {
        var items: [(hex: UInt32, text: String)] = []
        for (index, country) in stats.countries.prefix(2).enumerated() {
            items.append((YearReviewNeonMap.countryHex(at: index), YearReviewFormat.countryTitle(country)))
        }
        if stats.countries.count > 2 {
            items.append((YearReviewPalette.neonYellow, YearReviewCopyKey.neonLegendElsewhere.text()))
        }
        if stats.storyHasFlights {
            items.append((YearReviewPalette.neonViolet, YearReviewCopyKey.neonLegendFlights.text()))
        }
        return items
    }

    private var legend: some View {
        let items = legendItems
        return HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 { Spacer(minLength: 16) }
                HStack(spacing: 12) {
                    Capsule()
                        .fill(Color(yearReviewHex: item.hex))
                        .frame(width: 42, height: 4)
                        .shadow(color: Color(yearReviewHex: item.hex), radius: 4)
                    Text(item.text)
                        .font(YearReviewFont.neon(24))
                        .foregroundStyle(Self.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
        }
        .frame(width: 940, height: 34, alignment: .leading)
        .at(70, 1836)
    }
}

extension View {
    /// Neon: the view's own color bleeding into the dark around it.
    func yearReviewGlow(_ hex: UInt32, strength: Double) -> some View {
        shadow(color: Color(yearReviewHex: hex, opacity: 0.9 * strength), radius: 8)
            .shadow(color: Color(yearReviewHex: hex, opacity: 0.55 * strength), radius: 22)
            .shadow(color: Color(yearReviewHex: hex, opacity: 0.35 * strength), radius: 46)
    }
}

/// The faint square grid behind everything.
struct YearReviewNeonGrid: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = rect.minX
        while x <= rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
            x += 60
        }
        var y = rect.minY
        while y <= rect.maxY {
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
            y += 60
        }
        return path
    }
}

/// One headline row: a glowing number, what it counts, and a small note at the far end.
struct YearReviewNeonStatRow: View {
    var number: String
    var hex: UInt32
    var caption: String
    var captionHex: UInt32
    var note: String
    var noteHex: UInt32

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(width: 940, height: 1)
            HStack(alignment: .firstTextBaseline, spacing: 22) {
                Text(number)
                    .font(YearReviewFont.neonBold(110))
                    .tracking(-3)
                    .foregroundStyle(Color(yearReviewHex: hex))
                    .lineLimit(1)
                    .fixedSize()
                    .yearReviewGlow(hex, strength: 0.85)
                Text(caption)
                    .font(YearReviewFont.neon(36))
                    .foregroundStyle(Color(yearReviewHex: captionHex))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer(minLength: 8)
                Text(note.uppercased())
                    .font(YearReviewFont.neon(26))
                    .tracking(4)
                    .foregroundStyle(Color(yearReviewHex: noteHex))
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(width: 940, height: 132, alignment: .leading)
        }
        .frame(width: 940, alignment: .leading)
    }
}

/// The neon world: dim outlines, the year's countries lit, flights as glowing arcs, and
/// cities as points of light sized by the days spent there.
struct YearReviewNeonMap: View {
    var context: YearReviewStoryContext

    static let size = CGSize(width: 1080, height: 540)

    private var stats: YearReviewStats { context.stats }
    private var rect: CGRect { CGRect(origin: .zero, size: Self.size) }

    /// Pink for the country with the most days, cyan for the second, yellow for the rest.
    static func countryHex(at index: Int) -> UInt32 {
        switch index {
        case 0: return YearReviewPalette.neonPink
        case 1: return YearReviewPalette.neonCyan
        default: return YearReviewPalette.neonYellow
        }
    }

    private func hex(forCountry code: String?) -> UInt32 {
        guard let code, let index = stats.countries.firstIndex(where: { $0.id == code }) else {
            return YearReviewPalette.neonViolet
        }
        return Self.countryHex(at: index)
    }

    private var window: YearReviewMapWindow {
        var places: [(latitude: Double, longitude: Double)] = stats.storyCities.map { ($0.latitude, $0.longitude) }
        for line in YearReviewRouteLine.lines(for: stats) {
            places.append((line.from.latitude, line.from.longitude))
            places.append((line.to.latitude, line.to.longitude))
        }
        return YearReviewMapWindow.fitting(places, aspect: Double(Self.size.width / Self.size.height),
                                           minimumSpan: YearReviewMapWindow.storySpan(for: stats), padding: 1.25)
    }

    var body: some View {
        let window = self.window
        let lines = YearReviewRouteLine.lines(for: stats)
        let marks = cityMarks(window)
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: Self.size.width, height: Self.size.height)
            if let world = context.world {
                land(world, window)
            }
            arcs(lines, window).blur(radius: 6)
            arcs(lines, window).blur(radius: 2.2)
            arcs(lines, window)
            dots(marks)
            labels(marks)
            routeNote(lines, window)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0), .init(color: .black, location: 0.14),
                    .init(color: .black, location: 0.82), .init(color: .clear, location: 1)
                ],
                startPoint: .top, endPoint: .bottom)
        }
    }

    // MARK: Land

    @ViewBuilder
    private func land(_ world: YearReviewWorld, _ window: YearReviewMapWindow) -> some View {
        let visited = Set(stats.countries.map(\.id))
        Group {
            YearReviewLandShape(world: world, window: window, except: visited)
                .fill(Color(yearReviewHex: 0x0D1238, opacity: 0.55))
            YearReviewLandShape(world: world, window: window, except: visited)
                .stroke(Color(yearReviewHex: 0x4C6FD8, opacity: 0.38), lineWidth: 0.7)
            ForEach(Array(stats.countries.enumerated()), id: \.element.id) { index, country in
                let hex = Self.countryHex(at: index)
                let shape = YearReviewLandShape(world: world, window: window, only: [country.id])
                shape.fill(Color(yearReviewHex: hex, opacity: 0.10))
                shape.stroke(Color(yearReviewHex: hex), lineWidth: 1.1)
                    .shadow(color: Color(yearReviewHex: hex, opacity: 0.8), radius: 1.5)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    // MARK: Flights

    private func point(_ endpoint: YearReviewStats.Endpoint, _ window: YearReviewMapWindow) -> CGPoint {
        window.point(latitude: endpoint.latitude, longitude: endpoint.longitude, in: rect)
    }

    private func arcs(_ lines: [YearReviewRouteLine], _ window: YearReviewMapWindow) -> some View {
        ZStack {
            ForEach(lines) { line in
                arc(line, window)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private func arc(_ line: YearReviewRouteLine, _ window: YearReviewMapWindow) -> some View {
        let from = point(line.from, window)
        let to = point(line.to, window)
        // Each arc runs from one country's color to the other's.
        let gradient = LinearGradient(
            colors: [Color(yearReviewHex: hex(forCountry: line.from.countryCode)), Color(yearReviewHex: hex(forCountry: line.to.countryCode))],
            startPoint: UnitPoint(x: from.x / Self.size.width, y: from.y / Self.size.height),
            endPoint: UnitPoint(x: to.x / Self.size.width, y: to.y / Self.size.height))
        let width: CGFloat = line.isTop ? 4 : min(1.6 + CGFloat(line.count) * 0.25, 2.6)
        return YearReviewArcShape(from: from, to: to, lift: line.isTop ? 0.28 : 0.22)
            .stroke(gradient, style: StrokeStyle(lineWidth: width, lineCap: .round))
            .opacity(line.isTop ? 1 : 0.85)
    }

    @ViewBuilder
    private func routeNote(_ lines: [YearReviewRouteLine], _ window: YearReviewMapWindow) -> some View {
        if let top = lines.first(where: \.isTop) {
            let from = point(top.from, window)
            let to = point(top.to, window)
            if hypot(to.x - from.x, to.y - from.y) > 360 {
                let apex = YearReviewArcShape.point(from: from, to: to, lift: 0.28, at: 0.5).point
                let text = YearReviewCopyKey.neonRoute.text([
                    "from": YearReviewRouteLine.label(top.from), "to": YearReviewRouteLine.label(top.to),
                    "distance": YearReviewFormat.roundDistance(YearReviewFormat.meters(from: top.from, to: top.to), context.units),
                    "unit": context.units.short
                ])
                YearReviewLine(text: text.uppercased(), font: YearReviewFont.neon(15), color: Color(yearReviewHex: 0xC9B6FF),
                               lineHeight: 20, width: 520, alignment: .center, tracking: 3)
                    .at(min(max(apex.x - 260, 10), Self.size.width - 530), max(apex.y - 36, 78))
            }
        }
    }

    // MARK: Cities

    struct Mark: Identifiable {
        var id: String
        var center: CGPoint
        var radius: CGFloat
        var hex: UInt32
        var label: String
        var fontSize: CGFloat
        var labelSize: CGSize
        var labelCenter: CGPoint?
    }

    private func cityMarks(_ window: YearReviewMapWindow) -> [Mark] {
        let cities = stats.storyCities
        var marks: [Mark] = cities.enumerated().map { index, city in
            let isMajor = index < 2
            let label = isMajor
                ? YearReviewCopyKey.neonCityLabel.text(["city": city.name, "days": YearReviewFormat.count(city.days)]).uppercased()
                : city.name.uppercased()
            // Readable on a phone once the story is posted at a third of this size.
            let fontSize: CGFloat = isMajor ? 21 : 15
            return Mark(
                id: city.id,
                center: window.point(latitude: city.latitude, longitude: city.longitude, in: rect),
                radius: (0.9 + CGFloat(Double(max(city.days, 0)).squareRoot()) * 0.42) * 1.23,
                hex: hex(forCountry: city.countryCode),
                label: label,
                fontSize: fontSize,
                labelSize: CGSize(width: CGFloat(label.count) * fontSize * 0.78 + 12, height: fontSize * 1.3),
                labelCenter: nil)
        }
        let requests = marks.prefix(10).map {
            YearReviewLabelPlacer.Request(id: $0.id, anchor: $0.center, radius: $0.radius + 2, size: $0.labelSize)
        }
        // A label over another city's dot hides the dot it is not about.
        let dotFrames = marks.map {
            CGRect(x: $0.center.x - $0.radius - 2, y: $0.center.y - $0.radius - 2,
                   width: ($0.radius + 2) * 2, height: ($0.radius + 2) * 2)
        }
        let bounds = rect.insetBy(dx: 8, dy: 70)
        // The two main cities are always named, over a neighbor's dot if need be; the rest
        // are named only where they fit clear of every dot and of those two names.
        let major = YearReviewLabelPlacer.place(Array(requests.prefix(2)), in: bounds, gap: 5)
        var occupied = dotFrames
        for placement in major {
            if let mark = marks.first(where: { $0.id == placement.id }) {
                occupied.append(CGRect(x: placement.center.x - mark.labelSize.width / 2,
                                       y: placement.center.y - mark.labelSize.height / 2,
                                       width: mark.labelSize.width, height: mark.labelSize.height))
            }
        }
        let minor = YearReviewLabelPlacer.place(Array(requests.dropFirst(2)), in: bounds, avoiding: occupied, gap: 5)
        for placement in major + minor {
            if let index = marks.firstIndex(where: { $0.id == placement.id }) {
                marks[index].labelCenter = placement.center
            }
        }
        return marks
    }

    private func dots(_ marks: [Mark]) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewNeonDots(marks: marks, scale: 2.6)
                .fill(Color.white.opacity(0.12))
            YearReviewNeonDots(marks: marks, scale: 1)
                .fill(Color.white)
                .shadow(color: Color.white.opacity(0.9), radius: 2)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private func labels(_ marks: [Mark]) -> some View {
        ForEach(marks.filter { $0.labelCenter != nil }) { mark in
            label(mark)
        }
    }

    @ViewBuilder
    private func label(_ mark: Mark) -> some View {
        if let center = mark.labelCenter {
            let night = Color(yearReviewHex: YearReviewPalette.neonNight)
            Text(mark.label)
                .font(YearReviewFont.neonBold(mark.fontSize))
                .tracking(1.5)
                .foregroundStyle(Color(yearReviewHex: mark.hex))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: mark.labelSize.width, height: mark.labelSize.height)
                .shadow(color: night, radius: 1.5)
                .shadow(color: night, radius: 1.5)
                .at(center.x - mark.labelSize.width / 2, center.y - mark.labelSize.height / 2)
        }
    }
}

struct YearReviewNeonDots: Shape {
    var marks: [YearReviewNeonMap.Mark]
    var scale: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for mark in marks {
            let radius = mark.radius * scale
            path.addEllipse(in: CGRect(x: rect.minX + mark.center.x - radius, y: rect.minY + mark.center.y - radius,
                                       width: radius * 2, height: radius * 2))
        }
        return path
    }
}

/// Ground distance by month as one glowing line.
struct YearReviewNeonMonths: View {
    var stats: YearReviewStats
    var units: YearReviewUnits

    static let size = CGSize(width: 1000, height: 320)
    private static let chartTop: CGFloat = 40

    private var heights: [Double] {
        var months = Array(stats.monthlyGroundMeters.prefix(12))
        while months.count < 12 { months.append(0) }
        let tallest = months.max() ?? 0
        return months.map { tallest > 0 ? max($0, 0) / tallest : 0 }
    }

    static func points(_ heights: [Double]) -> [CGPoint] {
        heights.enumerated().map { index, value in
            CGPoint(x: 40 + CGFloat(index) * 920 / 11, y: chartTop + 210 - CGFloat(value) * 170)
        }
    }

    var body: some View {
        let points = Self.points(heights)
        let peak = stats.storyPeakMonth.flatMap { $0 < 12 ? $0 : nil }
        let stroke = LinearGradient(
            stops: [
                .init(color: Color(yearReviewHex: YearReviewPalette.neonCyan), location: 0),
                .init(color: Color(yearReviewHex: YearReviewPalette.neonViolet), location: 0.6),
                .init(color: Color(yearReviewHex: YearReviewPalette.neonPink), location: 1)
            ],
            startPoint: .leading, endPoint: .trailing)
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: Self.size.width, height: Self.size.height)
            YearReviewLine(text: YearReviewCopyKey.neonMonthsLabel.text(["unitPlural": units.plural]).uppercased(),
                           font: YearReviewFont.neon(26), color: Color(yearReviewHex: YearReviewPalette.neonLabel),
                           lineHeight: 34, width: 700, tracking: 4)
                .at(30, 0)
            YearReviewNeonLine(points: points, floor: Self.chartTop + 210, closed: true)
                .fill(LinearGradient(
                    colors: [Color(yearReviewHex: YearReviewPalette.neonViolet, opacity: 0.35),
                             Color(yearReviewHex: YearReviewPalette.neonViolet, opacity: 0)],
                    startPoint: .top, endPoint: .bottom))
                .frame(width: Self.size.width, height: Self.size.height)
            Rectangle()
                .fill(Color.white.opacity(0.13))
                .frame(width: 960, height: 1)
                .at(20, Self.chartTop + 210)
            line(points, stroke).blur(radius: 9)
            line(points, stroke).blur(radius: 3)
            line(points, stroke)
            letters(points, peak: peak)
            if let peak {
                peakMark(points[peak], month: peak)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }

    private func line(_ points: [CGPoint], _ stroke: LinearGradient) -> some View {
        YearReviewNeonLine(points: points, floor: nil, closed: false)
            .stroke(stroke, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            .frame(width: Self.size.width, height: Self.size.height)
    }

    private func letters(_ points: [CGPoint], peak: Int?) -> some View {
        ForEach(Array(points.enumerated()), id: \.offset) { index, point in
            YearReviewLine(
                text: YearReviewFormat.monthInitial(index),
                font: index == peak ? YearReviewFont.neonBold(24) : YearReviewFont.neon(24),
                color: Color(yearReviewHex: index == peak ? YearReviewPalette.neonPink : 0x6F7FA8),
                lineHeight: 30, width: 50, alignment: .center)
                .at(point.x - 25, Self.chartTop + 230)
        }
    }

    @ViewBuilder
    private func peakMark(_ point: CGPoint, month: Int) -> some View {
        let text = YearReviewCopyKey.neonMonthsPeak.text([
            "month": YearReviewFormat.monthShort(month),
            "distance": YearReviewFormat.distance(stats.monthlyGroundMeters[month], units),
            "unit": units.short
        ]).uppercased()
        Circle()
            .fill(Color(yearReviewHex: YearReviewPalette.neonPink, opacity: 0.25))
            .frame(width: 40, height: 40)
            .at(point.x - 20, point.y - 20)
        Circle()
            .fill(Color.white)
            .frame(width: 18, height: 18)
            .at(point.x - 9, point.y - 9)
        // Beside the peak, on whichever side has room.
        if point.x > 420 {
            YearReviewLine(text: text, font: YearReviewFont.neonBold(30), color: Color(yearReviewHex: 0xFF8BE6),
                           lineHeight: 36, width: 380, alignment: .trailing)
                .at(point.x - 18 - 380, point.y - 34)
        } else {
            YearReviewLine(text: text, font: YearReviewFont.neonBold(30), color: Color(yearReviewHex: 0xFF8BE6),
                           lineHeight: 36, width: 380, alignment: .leading)
                .at(point.x + 22, point.y - 34)
        }
    }
}

struct YearReviewNeonLine: Shape {
    var points: [CGPoint]
    /// When set, the curve never dips below it and a closed shape drops to it.
    var floor: CGFloat?
    var closed: Bool

    func path(in rect: CGRect) -> Path {
        guard let first = points.first, let last = points.last, points.count >= 2 else { return Path() }
        var path = Path()
        path.move(to: first)
        for segment in YearReviewRhythmModel.smoothSegments(through: points, floor: floor) {
            path.addCurve(to: segment.2, control1: segment.0, control2: segment.1)
        }
        if closed, let floor {
            path.addLine(to: CGPoint(x: last.x, y: floor))
            path.addLine(to: CGPoint(x: first.x, y: floor))
            path.closeSubpath()
        }
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
