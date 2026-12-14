import SwiftUI

/// Cover: the year's title, a watercolor map with the flights as arcs, two polaroids from
/// the cities with the most time, and four headline numbers.
struct YearReviewCoverFrame: View {
    var context: YearReviewStoryContext

    private var stats: YearReviewStats { context.stats }
    private var model: YearReviewCoverModel { YearReviewCoverModel(stats: context.stats, units: context.units) }

    var body: some View {
        let model = self.model
        return YearReviewScrapbookPage {
            title
            YearReviewCoverMap(context: context, routeNote: model.routeNote)
                .at(0, 560)
            stamp(model)
            polaroids
            callout(model)
            statStrip(model)
        }
    }

    // MARK: Title

    private var title: some View {
        ZStack(alignment: .topLeading) {
            YearReviewTape(tint: .yellow, width: 330, height: 96)
                .at(70, 118, rotate: -3)
            YearReviewLine.marker(YearReviewCopyKey.coverKicker.text(["year": String(stats.year)]), 76, lineHeight: 1.26, width: 300)
                .at(96, 118, rotate: -3)
            BrushStroke(seed: 3)
                .fill(Color(yearReviewHex: YearReviewPalette.highlighter, opacity: 0.9))
                .frame(width: 520, height: 58)
                .at(120, 452, rotate: -4)
            VStack(alignment: .leading, spacing: 0) {
                YearReviewLine.marker(YearReviewCopyKey.coverTitleLine1.text(), 172, lineHeight: 0.9, width: 700)
                YearReviewLine.marker(YearReviewCopyKey.coverTitleLine2.text(), 172, lineHeight: 0.9, width: 700)
            }
            .at(62, 220, rotate: -4)
            sparks("M10 20l22 16M6 50h24M12 78l20-14", size: CGSize(width: 70, height: 90))
                .at(30, 250)
            sparks("M20 70l14-22M40 60l24-16M10 40l6-26", size: CGSize(width: 80, height: 80))
                .at(610, 230)
        }
    }

    private func sparks(_ data: String, size: CGSize) -> some View {
        YearReviewSVGShape(data: data, viewBox: size)
            .stroke(Color(yearReviewHex: YearReviewPalette.sunshine), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            .frame(width: size.width, height: size.height)
    }

    // MARK: Stamp

    private func stamp(_ model: YearReviewCoverModel) -> some View {
        ZStack(alignment: .topLeading) {
            StampView(width: 210, height: 250, hex: YearReviewPalette.stampRed) {
                VStack(spacing: 4) {
                    stampArt(model)
                        .frame(width: 96, height: 84)
                    YearReviewNumberWithUnit(number: model.stampNumber, unit: "", size: 48, unitSize: 30,
                                             color: YearReviewPalette.cardColor, width: 164, alignment: .center)
                    YearReviewLine(text: model.stampCaption.uppercased(), font: YearReviewFont.caps(20),
                                   color: YearReviewPalette.cardColor, lineHeight: 24, width: 164, alignment: .center, tracking: 2)
                }
                .padding(.top, 14)
            }
            .at(790, 70, rotate: 7)
            PostmarkView(top: model.postmarkTop, bottom: model.postmarkBottom)
                .opacity(0.7)
                .at(700, 262)
        }
    }

    @ViewBuilder
    private func stampArt(_ model: YearReviewCoverModel) -> some View {
        if model.stampShowsPlane {
            YearReviewSilhouette.Airliner(degrees: -20)
                .fill(YearReviewPalette.cardColor)
        } else {
            YearReviewIcon(name: .route, size: 80, hex: YearReviewPalette.card, lineWidth: 4.5)
        }
    }

    // MARK: Polaroids

    @ViewBuilder private var polaroids: some View {
        let cities = YearReviewAssets.photoCities(stats)
        if cities.count >= 2 {
            polaroid(cities[0], size: CGSize(width: 400, height: 290), seed: 11)
                .at(600, 1040, rotate: 5)
            YearReviewTape(tint: .kraft, width: 150)
                .at(740, 1016, rotate: -8)
            polaroid(cities[1], size: CGSize(width: 380, height: 270), seed: 23)
                .at(70, 1100, rotate: -6)
            YearReviewTape(tint: .pink, width: 150)
                .at(190, 1076, rotate: 4)
        } else if let only = cities.first {
            polaroid(only, size: CGSize(width: 440, height: 300), seed: 11)
                .at(300, 1052, rotate: -3)
            YearReviewTape(tint: .kraft, width: 170)
                .at(455, 1030, rotate: 5)
        } else {
            VStack(spacing: 12) {
                YearReviewDoodle(kind: .suitcase, width: 230)
                YearReviewLine.hand(YearReviewCopyKey.coverNoCities.text(), 46, color: YearReviewPalette.softInkColor,
                                    width: 700, alignment: .center)
            }
            .frame(width: 700)
            .at(190, 1130, rotate: -2)
        }
    }

    private func polaroid(_ city: YearReviewStats.City, size: CGSize, seed: UInt64) -> some View {
        PolaroidView(
            image: context.photo(for: city),
            caption: city.name,
            pictureSize: size,
            placeholderHex: context.countryHex(city.countryCode),
            seed: seed &+ YearReviewRandom.seed(for: city.id) % 1_000
        )
    }

    // MARK: Callout and numbers

    private func callout(_ model: YearReviewCoverModel) -> some View {
        ZStack(alignment: .topLeading) {
            BrushStroke(seed: 9)
                .fill(Color(yearReviewHex: YearReviewPalette.highlighter, opacity: 0.85))
                .frame(width: 980, height: 86)
                .at(50, 1478, rotate: -1.5)
            YearReviewLine.hand(model.callout, 56, width: 920, alignment: .center)
                .frame(width: 1000)
                .at(40, 1492, rotate: -1.5)
        }
    }

    private func statStrip(_ model: YearReviewCoverModel) -> some View {
        let columnWidth = CGFloat(980) / CGFloat(max(model.stats.count, 1))
        return ZStack(alignment: .topLeading) {
            YearReviewRoughLine(seed: 4)
                .stroke(YearReviewPalette.inkColor.opacity(0.5), lineWidth: 2)
                .frame(width: 980, height: 6)
                .at(50, 1607)
            HStack(alignment: .top, spacing: 0) {
                ForEach(model.stats) { stat in
                    statColumn(stat, width: columnWidth)
                }
            }
            .at(50, 1640)
            ForEach(Array(model.stats.indices.dropFirst()), id: \.self) { index in
                YearReviewDashedRule()
                    .stroke(YearReviewPalette.inkColor.opacity(0.33), style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
                    .frame(width: 2, height: 196)
                    .at(50 + columnWidth * CGFloat(index), 1640)
            }
        }
    }

    private func statColumn(_ stat: YearReviewCoverModel.Stat, width: CGFloat) -> some View {
        VStack(spacing: 6) {
            YearReviewIcon(name: stat.icon, size: 60, hex: stat.iconHex)
            YearReviewNumberWithUnit(number: stat.number, unit: stat.unit, size: 74, unitSize: 36,
                                     width: width - 16, alignment: .center)
            YearReviewLine.hand(stat.label, 38, width: width - 12, alignment: .center)
        }
        .frame(width: width)
    }
}

/// A vertical line for dashed dividers.
struct YearReviewDashedRule: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

/// The cover's map: land in a green wash, the year's countries in color, each flight
/// route as one dashed arc, and the two cities with the most time called out by hand.
struct YearReviewCoverMap: View {
    var context: YearReviewStoryContext
    var routeNote: (line1: String, line2: String)?

    static let size = CGSize(width: 1080, height: 605)

    private var rect: CGRect { CGRect(origin: .zero, size: Self.size) }
    private var stats: YearReviewStats { context.stats }

    private var window: YearReviewMapWindow {
        var places: [(latitude: Double, longitude: Double)] = []
        for city in stats.storyCities.prefix(12) {
            places.append((city.latitude, city.longitude))
        }
        for line in YearReviewRouteLine.lines(for: stats) {
            places.append((line.from.latitude, line.from.longitude))
            places.append((line.to.latitude, line.to.longitude))
        }
        return YearReviewMapWindow.fitting(places, aspect: Double(Self.size.width / Self.size.height),
                                           minimumSpan: YearReviewMapWindow.storySpan(for: stats))
    }

    var body: some View {
        let window = self.window
        let lines = YearReviewRouteLine.lines(for: stats)
        let cities = Array(stats.storyCities.prefix(2))
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: Self.size.width, height: Self.size.height)
            if let world = context.world {
                land(world, window)
            }
            routes(lines, window)
            note(lines, window)
            cityMarks(cities, window)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }

    // MARK: Land

    private func codes(_ slice: ArraySlice<YearReviewStats.Country>) -> Set<String> {
        Set(slice.map(\.id))
    }

    @ViewBuilder
    private func land(_ world: YearReviewWorld, _ window: YearReviewMapWindow) -> some View {
        let visited = Set(stats.countries.map(\.id))
        let first = codes(stats.countries.prefix(1))
        let second = codes(stats.countries.dropFirst().prefix(1))
        let others = codes(stats.countries.dropFirst(2))
        Group {
            YearReviewWash(shape: YearReviewLandShape(world: world, window: window, except: visited),
                           hex: YearReviewPalette.land, fine: true, edge: 0, opacity: 0.95)
            if !others.isEmpty {
                YearReviewWash(shape: YearReviewLandShape(world: world, window: window, only: others),
                               hex: YearReviewPalette.gold, fine: true, edge: 1.5)
            }
            if !second.isEmpty {
                YearReviewWash(shape: YearReviewLandShape(world: world, window: window, only: second),
                               hex: YearReviewPalette.blue, fine: true, edge: 1.5)
            }
            if !first.isEmpty {
                YearReviewWash(shape: YearReviewLandShape(world: world, window: window, only: first),
                               hex: YearReviewPalette.red, fine: true, edge: 1.5)
            }
            YearReviewLandShape(world: world, window: window)
                .stroke(Color(yearReviewHex: YearReviewPalette.coast, opacity: 0.55), lineWidth: 0.9)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }

    // MARK: Flights

    private func point(_ endpoint: YearReviewStats.Endpoint, _ window: YearReviewMapWindow) -> CGPoint {
        window.point(latitude: endpoint.latitude, longitude: endpoint.longitude, in: rect)
    }

    private func lift(_ line: YearReviewRouteLine) -> CGFloat {
        line.isTop ? 0.3 : 0.2
    }

    @ViewBuilder
    private func routes(_ lines: [YearReviewRouteLine], _ window: YearReviewMapWindow) -> some View {
        ForEach(lines) { line in
            YearReviewArcShape(from: point(line.from, window), to: point(line.to, window), lift: lift(line))
                .stroke(
                    YearReviewPalette.inkColor.opacity(line.isTop ? 0.92 : 0.45),
                    style: StrokeStyle(lineWidth: line.isTop ? 4.5 : 2.2, lineCap: .round, dash: line.isTop ? [14, 11] : [5, 8])
                )
                .frame(width: Self.size.width, height: Self.size.height)
        }
        if let top = lines.first(where: \.isTop) ?? lines.first {
            plane(on: top, window)
        }
    }

    private func plane(on line: YearReviewRouteLine, _ window: YearReviewMapWindow) -> some View {
        let from = point(line.from, window)
        let to = point(line.to, window)
        // Fly left to right so the plane is never upside down.
        let start = from.x <= to.x ? from : to
        let end = from.x <= to.x ? to : from
        let spot = YearReviewArcShape.point(from: start, to: end, lift: lift(line), at: 0.5)
        return YearReviewSilhouette.Airliner(degrees: spot.degrees)
            .fill(YearReviewPalette.inkColor)
            .frame(width: 66, height: 66)
            .at(spot.point.x - 33, spot.point.y - 33)
    }

    @ViewBuilder
    private func note(_ lines: [YearReviewRouteLine], _ window: YearReviewMapWindow) -> some View {
        if let routeNote, let top = lines.first(where: \.isTop) {
            let from = point(top.from, window)
            let to = point(top.to, window)
            if hypot(to.x - from.x, to.y - from.y) > 380 {
                let apex = YearReviewArcShape.point(from: from, to: to, lift: lift(top), at: 0.5).point
                let spot = Self.notePlacement(apex: apex, avoiding: cityLabelFrames(window))
                let centerX = spot.x
                let noteTop = spot.y
                VStack(spacing: 2) {
                    YearReviewLine.hand(routeNote.line1, 40, color: Color(yearReviewHex: 0x2B3A4A), width: 400, alignment: .center)
                    YearReviewLine.hand(routeNote.line2, 32, color: Color(yearReviewHex: 0x2B3A4A), width: 400, alignment: .center)
                }
                .at(centerX - 200, noteTop, rotate: -3)
            }
        }
    }

    /// Where the route note goes: under the arc's top, unless a city's label is there, then
    /// above it, then sideways. Returns the note's center x and top.
    static func notePlacement(apex: CGPoint, avoiding labels: [CGRect]) -> CGPoint {
        let clampX = { (x: CGFloat) in min(max(x, 220), size.width - 220) }
        let candidates = [
            CGPoint(x: clampX(apex.x), y: min(max(apex.y + 150, 190), 380)),
            CGPoint(x: clampX(apex.x), y: max(apex.y - 120, 10)),
            CGPoint(x: clampX(apex.x + 220), y: min(max(apex.y + 150, 190), 380)),
            CGPoint(x: clampX(apex.x - 220), y: min(max(apex.y + 150, 190), 380)),
            CGPoint(x: clampX(apex.x), y: min(max(apex.y + 260, 190), 500))
        ]
        for spot in candidates {
            let frame = CGRect(x: spot.x - 190, y: spot.y, width: 380, height: 84)
            if !labels.contains(where: { $0.intersects(frame) }) { return spot }
        }
        return candidates[0]
    }

    /// The handwritten city labels' boxes, as `cityMarks` places them.
    private func cityLabelFrames(_ window: YearReviewMapWindow) -> [CGRect] {
        let cities = Array(stats.storyCities.prefix(2))
        let points = cities.map { window.point(latitude: $0.latitude, longitude: $0.longitude, in: rect) }
        return cities.indices.map { index in
            let center = Self.labelCenter(index: index, points: points)
            return CGRect(x: center.x - 130, y: center.y - 44, width: 260, height: 88)
        }
    }

    // MARK: Cities

    @ViewBuilder
    private func cityMarks(_ cities: [YearReviewStats.City], _ window: YearReviewMapWindow) -> some View {
        let points = cities.map { window.point(latitude: $0.latitude, longitude: $0.longitude, in: rect) }
        ForEach(Array(cities.enumerated()), id: \.element.id) { index, city in
            let spot = points[index]
            let labelCenter = Self.labelCenter(index: index, points: points)
            Circle()
                .fill(Color(yearReviewHex: index == 0 ? YearReviewPalette.stampRed : YearReviewPalette.penBlue))
                .overlay(Circle().stroke(YearReviewPalette.cardColor, lineWidth: 3))
                .frame(width: 18, height: 18)
                .at(spot.x - 9, spot.y - 9)
            YearReviewPointerShape(from: labelCenter, to: spot)
                .stroke(YearReviewPalette.inkColor, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .frame(width: Self.size.width, height: Self.size.height)
            VStack(spacing: -4) {
                YearReviewLine.hand(city.name, 46, lineHeight: 0.9, width: 260, alignment: .center)
                YearReviewLine.hand(YearReviewCoverModel.cityDays(city), 34, lineHeight: 0.95, width: 260, alignment: .center)
            }
            .at(labelCenter.x - 130, labelCenter.y - 38, rotate: index == 0 ? -4 : -6)
        }
    }

    /// Where a city's handwritten label goes: below its dot and a little outward, or
    /// above when the two cities are close enough for their labels to collide.
    static func labelCenter(index: Int, points: [CGPoint]) -> CGPoint {
        let spot = points[index]
        var dx: CGFloat = spot.x < size.width / 2 ? -80 : 100
        var dy: CGFloat = 150
        if index == 1, let first = points.first, hypot(first.x - spot.x, first.y - spot.y) < 300 {
            dy = -130
            dx = spot.x >= first.x ? 110 : -110
        }
        let x = min(max(spot.x + dx, 140), size.width - 140)
        let y = min(max(spot.y + dy, 50), 440)
        return CGPoint(x: x, y: y)
    }
}

/// A hand-drawn arrow from a label toward a dot, stopping short of both.
struct YearReviewPointerShape: Shape {
    var from: CGPoint
    var to: CGPoint

    func path(in rect: CGRect) -> Path {
        let dx = to.x - from.x
        let dy = to.y - from.y
        let length = hypot(dx, dy)
        guard length > 90 else { return Path() }
        let ux = dx / length
        let uy = dy / length
        let start = CGPoint(x: from.x + ux * 52, y: from.y + uy * 52)
        let end = CGPoint(x: to.x - ux * 20, y: to.y - uy * 20)
        let middle = CGPoint(x: (start.x + end.x) / 2 - uy * 16, y: (start.y + end.y) / 2 + ux * 16)
        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: end, control: middle)
        // Arrowhead: two barbs swung back from the tip along the curve's last direction.
        let tx = end.x - middle.x
        let ty = end.y - middle.y
        let tangent = max(hypot(tx, ty), 0.001)
        let bx = tx / tangent
        let by = ty / tangent
        let barb: CGFloat = 18
        let spread: CGFloat = 0.5
        let left = CGPoint(
            x: end.x - barb * (bx * cos(spread) - by * sin(spread)),
            y: end.y - barb * (by * cos(spread) + bx * sin(spread))
        )
        let right = CGPoint(
            x: end.x - barb * (bx * cos(-spread) - by * sin(-spread)),
            y: end.y - barb * (by * cos(-spread) + bx * sin(-spread))
        )
        path.move(to: left)
        path.addLine(to: end)
        path.addLine(to: right)
        return path.yearReviewRough(frequency: 0.06, amplitude: 1.5, seed: 9, step: 6)
    }
}
