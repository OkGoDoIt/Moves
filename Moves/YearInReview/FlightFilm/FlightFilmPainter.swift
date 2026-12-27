import CoreGraphics
import CoreText
import Foundation

/// The layer over the globe: airports, the plane, name labels, the title, and the numbers.
///
/// Draws in design points with y down (`FlightFilmRenderer` sets that up), in the raw
/// colors of the style. Every word comes from `FlightFilmCopy.json`.
final class FlightFilmPainter {
    private typealias M = FlightFilmMath

    let plan: FlightFilmPlan
    let style: FlightFilmStyle
    let units: YearReviewUnits

    let layout: FlightFilmLayout
    /// Where the words go in "Route by route"; nil in the other layout.
    let route: FlightFilmRouteLayout?
    private let routeRows: RouteRows?
    /// Too little time for each flight to read more than its city.
    let isSimple: Bool
    /// The headlines' type, by their first leg, once each has been fitted.
    var headlineTypes: [Int: HeadlineType] = [:]
    /// Which way each airport's tag goes, by headline and end.
    var tagSides: [Int: CGPoint] = [:]
    private let space = CGColorSpaceCreateDeviceRGB()
    private let dates: DateFormatter
    private let newYear: Date
    private let monthInitials: [String]
    private var fonts: [String: CTFont] = [:]

    /// Fades shrink with the legs, so a fast video still shows one thing after another.
    private let hurry: Double
    /// When legs pass in a blink, a label only at the first landing in each place.
    private let labelsOnlyNewPlaces: Bool
    private let stopOnlyPlaces: Set<Int>
    private let block: Block
    /// Where the numbers begin, and whether there are any, in either layout.
    private let rowsTop: Double
    private let hasRows: Bool
    /// The names of the places reached so far, when asked for.
    private var list: FlightFilmPlaceList?
    /// Where each name sits beside its airport in the last picture.
    private lazy var finaleLabels: [FinaleLabel] = makeFinaleLabels()

    init(plan: FlightFilmPlan, style: FlightFilmStyle, units: YearReviewUnits) {
        YearReviewFonts.registerIfNeeded()
        self.plan = plan
        self.style = style
        self.units = units
        layout = plan.layout
        let average = (plan.finaleStart - plan.opening) / Double(plan.legs.count)
        hurry = M.clamp(average / 1.1, 0.25, 1)
        labelsOnlyNewPlaces = average < 0.5

        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        newYear = gregorian.date(from: DateComponents(year: plan.year, month: 1, day: 1)) ?? .distantPast
        dates = DateFormatter()
        dates.locale = .autoupdatingCurrent
        dates.calendar = gregorian
        dates.timeZone = gregorian.timeZone
        dates.setLocalizedDateFormatFromTemplate("MMMd")
        monthInitials = (0..<12).map { YearReviewFormat.monthInitial($0) }

        var stays: Set<Int> = [plan.legs[0].from]
        for leg in plan.legs where !leg.isPassedThrough { stays.insert(leg.to) }
        stopOnlyPlaces = Set(plan.places.indices).subtracting(stays)
        let block = Block(plan: plan, units: units)
        self.block = block
        isSimple = plan.secondsPerFlight < 1
        let route = plan.options.layout == .routes ? FlightFilmRouteLayout.make(plan.options) : nil
        self.route = route
        let routeRows = route.map { RouteRows(plan: plan, units: units, route: $0) }
        self.routeRows = routeRows
        rowsTop = routeRows?.top ?? block.top
        hasRows = routeRows?.hasRows ?? block.hasRows
        // Without numbers, where they would have ended: the apps' own buttons are below.
        let floor = hasRows ? rowsTop - 32 * layout.wordsScale : layout.wordsTop + 320 * layout.wordsScale
        let moreText = { FlightFilmCopyKey.placeListMore.text(["count": YearReviewFormat.count($0)]) }
        let measure = { Self.makeLine($0, Self.makeFont(style.pillFace, isBold: $1, $2)).width }
        list = nil
        // Under the headlines, which have to be fitted first.
        let ceiling = route.map { lowestHeadline($0) + 46 * $0.scale }
        list = FlightFilmPlaceList(plan: plan, floor: floor, ceiling: ceiling, moreText: moreText, measure: measure)
    }

    /// Where the words at the bottom begin: the numbers, or the names in lines above them.
    private func wordsTop(at time: Double) -> Double {
        guard let list, list.isAtBottom else { return rowsTop }
        return min(list.frame(at: time).minY, rowsTop)
    }

    /// Labels stop where the words begin; beside them there is room to the bottom.
    func labelBottom(at time: Double) -> Double {
        layout.wordsAtSide ? layout.labelBottom : min(wordsTop(at: time) - (route == nil ? 38 : 8) * layout.wordsScale, layout.height - 160)
    }

    private var hasWordsBelow: Bool { hasRows || list?.isAtBottom == true }

    func paint(at time: Double, camera: FlightFilmCamera, in context: CGContext, scale: Double) {
        let readout = plan.readout(at: time)
        context.setAllowsAntialiasing(true)
        context.setShouldSmoothFonts(false)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        paintAirports(at: time, camera: camera, isFinale: time > plan.finaleStart, in: context)
        if plan.options.showsPlane { paintPlane(at: time, camera: camera, in: context, scale: scale) }
        paintShade(at: time, in: context)
        if let route { paintHeadlineShade(at: time, route, in: context) }
        if time > plan.finaleStart, plan.options.showsFinale {
            paintFinaleLabels(at: time, camera: camera, in: context)
        } else if let route {
            paintTags(at: time, camera: camera, route, in: context)
        } else {
            paintLabels(at: time, camera: camera, in: context)
        }
        if plan.options.showsTitle { paintTitle(at: time, in: context, scale: scale) }
        if let route, let routeRows {
            paintHeadline(at: time, route, in: context)
            paintRouteNumbers(readout, at: time, rows: routeRows, route, in: context)
        } else {
            paintNumbers(readout, at: time, in: context)
        }
        paintPlaceList(at: time, in: context, scale: scale)
    }

    // MARK: On the globe

    private func paintAirports(at time: Double, camera: FlightFilmCamera, isFinale: Bool, in context: CGContext) {
        // Route by route, the place ahead has its dot from the take-off.
        let ahead = route == nil || isFinale ? nil : plan.legs[plan.legIndex(at: time)]
        for (index, landedAt) in plan.placeTimes.sorted(by: { $0.key < $1.key }) {
            let shownAt = ahead?.to == index ? min(landedAt, ahead?.start ?? landedAt) : landedAt
            guard time >= shownAt - 0.05, time >= plan.opening - 0.7 * min(plan.opening, 1) else { continue }
            let spot = plan.places[index].point * 1.001
            guard camera.sees(spot) else { continue }
            let place = camera.project(spot)
            let center = CGPoint(x: place.x, y: place.y)
            if !isFinale, let landed = lastLanding(at: index, before: time) {
                let part = (time - landed) / 0.9
                context.setStrokeColor(color(style.ink, (1 - part) * 0.9))
                context.setLineWidth(4 * (1 - part) + 1)
                context.strokeEllipse(in: CGRect(center: center, radius: 10 + part * 85))
            }
            let isEnd = ahead.map { $0.from == index || $0.to == index } ?? false
            let radius: CGFloat = isEnd ? 11 : stopOnlyPlaces.contains(index) ? 5 : 8
            let dot = CGRect(center: center, radius: radius)
            context.setFillColor(color(style.dot))
            context.fillEllipse(in: dot)
            context.setStrokeColor(color(style.dotEdge))
            context.setLineWidth(3)
            context.strokeEllipse(in: dot)
        }
    }

    /// The landing whose ring is still spreading.
    private func lastLanding(at place: Int, before time: Double) -> Double? {
        plan.legs.last { $0.to == place && $0.kind != .hidden && time >= $0.end && time < $0.end + 0.9 }?.end
    }

    private func paintPlane(at time: Double, camera: FlightFilmCamera, in context: CGContext, scale: Double) {
        let leg = plan.legs[plan.legIndex(at: time)]
        guard leg.kind == .flight, time > plan.opening - 0.5, time < plan.finaleStart + 0.1 else { return }
        let part = plan.progress(of: leg, at: time)
        let alpha = min(M.step(leg.start - 0.02, leg.start + 0.12 * hurry, time),
                        1 - M.step(leg.end - 0.06 * hurry, leg.end + 0.1 * hurry, time))
        let spot = plan.point(on: leg, part)
        guard alpha > 0.01, camera.sees(spot) else { return }
        let above = M.normalized(spot)
        let course = M.normalized(plan.point(on: leg, part + 0.002) - plan.point(on: leg, max(part - 0.002, 0)))
        // Half of the climb is enough: at the full slope the plane is all nose at take-off.
        let ahead = M.normalized(course - above * (M.dot(course, above) * 0.6))
        let level = M.normalized(ahead - above * M.dot(ahead, above))
        let size = planeSize(leg, camera: camera) * M.mix(0.55, 1, M.step(0, 0.16, min(part, 1 - part) + 0.02))
        let bank = 0.28 * sin(2 * .pi * part) * (leg.angle > 0.5 ? 1 : 0.3)

        // Its shadow, on the ground a little behind.
        let ground = above * 1.0005 - level * (leg.height * 0.25)
        if let frame = planeFrame(at: ground, ahead: level, bank: 0, size: size * 0.95, camera: camera) {
            var transform = frame
            if let outline = Self.planeOutline.copy(using: &transform) {
                // Drawn far off the picture, only the blurred shadow falls on it. A shadow's
                // offset is in pixels, whatever the scale.
                let away = 6_000.0
                context.saveGState()
                context.setShadow(offset: CGSize(width: away * scale, height: 0), blur: 11 * scale,
                                  color: color(FlightFilmColor(0, 0, 0), alpha * 0.45))
                context.translateBy(x: -away, y: 0)
                context.addPath(outline)
                context.setFillColor(color(FlightFilmColor(0, 0, 0)))
                context.fillPath()
                context.restoreGState()
            }
        }
        guard let frame = planeFrame(at: spot, ahead: ahead, bank: bank, size: size, camera: camera) else { return }
        context.saveGState()
        context.setAlpha(alpha)
        context.concatenate(frame)
        context.beginTransparencyLayer(in: CGRect(x: -1.6, y: -1.6, width: 3.2, height: 3.2), auxiliaryInfo: nil)
        paintAirliner(in: context)
        context.endTransparencyLayer()
        if !style.isDashed { paintPlaneLights(at: time, in: context) }
        context.restoreGState()
    }

    /// Half its length. Route by route it is larger, and goes by how long the route looks: over
    /// a short hop a large plane would hide the line.
    private func planeSize(_ leg: FlightFilmPlan.Leg, camera: FlightFilmCamera) -> Double {
        guard route != nil else { return M.mix(56, 96, M.clamp(leg.angle * 2.2)) }
        let long = leg.angle * FlightFilmLayout.focal * layout.height / 2 / camera.distance
        return M.mix(70, 118, M.clamp((long - 250) / 500))
    }

    /// From the plane's own drawing (nose at x 1, right wingtip near y 1) to the picture,
    /// lying in the globe's surface, so it foreshortens with it.
    private func planeFrame(at spot: FlightFilmVector, ahead: FlightFilmVector, bank: Double, size: Double, camera: FlightFilmCamera) -> CGAffineTransform? {
        let above = M.normalized(spot)
        let side = M.normalized(M.cross(ahead, above))
        let step = 0.004
        let origin = camera.project(spot)
        let nose = camera.project(spot + ahead * step)
        let wing = camera.project(spot + side * (step * cos(bank)) - above * (step * sin(bank)))
        let perPoint = size / (step * FlightFilmLayout.focal * layout.height / 2 / origin.depth)
        let transform = CGAffineTransform(
            a: (nose.x - origin.x) * perPoint, b: (nose.y - origin.y) * perPoint,
            c: (wing.x - origin.x) * perPoint, d: (wing.y - origin.y) * perPoint, tx: origin.x, ty: origin.y)
        // Seen exactly edge-on there is nothing to draw.
        return abs(transform.a * transform.d - transform.b * transform.c) > 1 ? transform : nil
    }

    private static func wing(_ side: CGFloat) -> CGPath {
        polygon([(0.2, 0.07), (-0.2, 0.92), (-0.27, 0.99), (-0.33, 0.98), (-0.14, 0.38), (-0.13, 0.07)], side)
    }

    private static func tail(_ side: CGFloat) -> CGPath {
        polygon([(-0.72, 0.04), (-0.93, 0.36), (-1, 0.36), (-0.93, 0.03)], side)
    }

    private static func polygon(_ points: [(CGFloat, CGFloat)], _ side: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1 * side) })
        path.closeSubpath()
        return path
    }

    private static let fuselage: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 1, y: 0))
        path.addCurve(to: CGPoint(x: 0.7, y: 0.095), control1: CGPoint(x: 0.96, y: 0.07), control2: CGPoint(x: 0.84, y: 0.095))
        path.addLine(to: CGPoint(x: -0.5, y: 0.095))
        path.addCurve(to: CGPoint(x: -1.04, y: 0), control1: CGPoint(x: -0.75, y: 0.085), control2: CGPoint(x: -0.95, y: 0.03))
        path.addCurve(to: CGPoint(x: -0.5, y: -0.095), control1: CGPoint(x: -0.95, y: -0.03), control2: CGPoint(x: -0.75, y: -0.085))
        path.addLine(to: CGPoint(x: 0.7, y: -0.095))
        path.addCurve(to: CGPoint(x: 1, y: 0), control1: CGPoint(x: 0.84, y: -0.095), control2: CGPoint(x: 0.96, y: -0.07))
        path.closeSubpath()
        return path
    }()

    private static let planeOutline: CGPath = [wing(1), wing(-1), tail(1), tail(-1)].reduce(fuselage) { $0.union($1) }

    private func paintAirliner(in context: CGContext) {
        for side in [CGFloat(1), -1] {
            context.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0.29 * side - 0.04, width: 0.24, height: 0.08),
                                   cornerWidth: 0.04, cornerHeight: 0.04, transform: nil))
            context.setFillColor(color(style.planeShade))
            context.fillPath()
        }
        for side in [CGFloat(1), -1] {
            let far = side > 0 ? style.plane : style.planeShade
            fill(Self.wing(side), from: CGPoint.zero, to: CGPoint(x: -0.3, y: side), [style.plane, far], [0, 1], in: context)
            context.addPath(Self.tail(side))
            context.setFillColor(color(far))
            context.fillPath()
        }
        fill(Self.fuselage, from: CGPoint(x: 0, y: -0.095), to: CGPoint(x: 0, y: 0.095),
             [style.planeShade, style.plane, style.plane], [0, 0.45, 1], in: context)
        context.addLines(between: [CGPoint(x: -0.66, y: -0.012), CGPoint(x: -1.02, y: -0.02), CGPoint(x: -1.02, y: 0.02), CGPoint(x: -0.66, y: 0.012)])
        context.setFillColor(color(style.planeStripe))
        context.fillPath()
        context.move(to: CGPoint(x: 0.9, y: -0.045))
        context.addQuadCurve(to: CGPoint(x: 0.9, y: 0.045), control: CGPoint(x: 0.95, y: 0))
        context.addLine(to: CGPoint(x: 0.85, y: 0.055))
        context.addQuadCurve(to: CGPoint(x: 0.85, y: -0.055), control: CGPoint(x: 0.88, y: 0))
        context.closePath()
        context.setFillColor(color(FlightFilmColor(hex: 0x2B3060)))
        context.fillPath()
    }

    /// Green to starboard, red to port, and the white strobe.
    private func paintPlaneLights(at time: Double, in context: CGContext) {
        context.setBlendMode(.plusLighter)
        light(at: CGPoint(x: -0.29, y: 0.98), radius: 0.14, FlightFilmColor(hex: 0x3CFF96, alpha: 0.95), in: context)
        light(at: CGPoint(x: -0.29, y: -0.98), radius: 0.14, FlightFilmColor(hex: 0xFF3C46, alpha: 0.95), in: context)
        if (time * 1.6).truncatingRemainder(dividingBy: 1) < 0.12 {
            light(at: CGPoint(x: -0.1, y: 0), radius: 0.42, .white, in: context)
        }
        context.setBlendMode(.normal)
    }

    private func light(at center: CGPoint, radius: CGFloat, _ tint: FlightFilmColor, in context: CGContext) {
        guard let gradient = gradient([tint, tint.opacity(0)], [0, 1]) else { return }
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    // MARK: Name labels

    private struct Label {
        var place: Int
        var note: String?
        var alpha: Double
        var isSmall: Bool
        var isAbove: Bool
    }

    private func paintLabels(at time: Double, camera: FlightFilmCamera, in context: CGContext) {
        guard plan.options.placeNames != .none else { return }
        var labels: [Label] = []
        let first = plan.legs[0]
        if time < first.start + 0.6 {
            let alpha = M.step(plan.opening - 0.8, plan.opening - 0.4, time)
                * (1 - M.step(first.start + 0.2 * hurry, first.start + 0.5 * hurry, time))
            labels.append(Label(place: first.from, note: note(forDay: first.departureDay), alpha: alpha, isSmall: false,
                                isAbove: leavesDownward(first, camera: camera)))
        }
        var seen: Set<Int> = [first.from]
        for (index, leg) in plan.legs.enumerated() {
            let isNew = seen.insert(leg.to).inserted
            let next = index + 1 < plan.legs.count ? plan.legs[index + 1] : nil
            let leaves = next.map { $0.start + 0.35 * hurry } ?? plan.duration + 1
            let alpha = M.step(leg.end - 0.18 * hurry, leg.end + 0.06 * hurry, time) * (1 - M.step(leaves, leaves + 0.25 * hurry, time))
            guard alpha > 0, isNew || !labelsOnlyNewPlaces else { continue }
            let isShort = leg.kind == .flight && leg.isPassedThrough
            guard !isShort || plan.options.shortStops == .label else { continue }
            let note = isShort
                ? (leg.stop == .layover ? FlightFilmCopyKey.layover : .stopover).text()
                : self.note(forDay: leg.arrivalDay)
            labels.append(Label(place: leg.to, note: note, alpha: alpha, isSmall: isShort,
                                isAbove: next.map { leavesDownward($0, camera: camera) } ?? false))
        }
        let labelBottom = labelBottom(at: time)
        for label in labels.sorted(by: { $0.alpha < $1.alpha }) {
            let spot = plan.places[label.place].point * 1.001
            guard camera.sees(spot) else { continue }
            let place = camera.project(spot)
            guard place.y > layout.labelTop, place.y < labelBottom, place.x > -60, place.x < layout.width + 60 else { continue }
            let size = label.isSmall ? 0.8 : 1
            let y = label.isAbove ? place.y - 62 - 74 * size : place.y + 62
            let name = text(for: plan.places[label.place])
            let flag = flag(for: plan.places[label.place])
            let width = pillWidth(name, note: label.note, hasFlag: flag != nil, size: size)
            let beside = clearOfList(center: place.x, width: width, top: y, height: 74 * size, at: time)
            paintPill(name, note: label.note, flag: flag,
                      alpha: label.alpha * clearOfNumbers(y + 74 * size, at: time) * beside.opacity,
                      center: beside.center, top: y, anchor: CGPoint(x: place.x, y: place.y + (label.isAbove ? -10 : 10)), size: size, in: context)
        }
    }

    /// A label carried down by the camera is gone before its bottom edge reaches the numbers.
    private func clearOfNumbers(_ bottom: Double, at time: Double) -> Double {
        guard !layout.wordsAtSide, hasWordsBelow else { return 1 }
        let top = wordsTop(at: time)
        return 1 - M.step(top - 70, top - 10, bottom)
    }

    /// A label beside the list of places moves over, and fades where there is no room to.
    private func clearOfList(center: Double, width: Double, top: Double, height: Double, at time: Double) -> (center: Double, opacity: Double) {
        guard let list, !list.isAtBottom || layout.wordsAtSide else { return (center, 1) }
        let names = list.frame(at: time)
        let edge = names.maxX + 20
        let shared = min(top + height, names.maxY) - max(top, names.minY)
        let near = M.step(-36, 12, shared)
        let left = M.clamp(center - width / 2, 40, max(layout.width - 40 - width, 40))
        guard near > 0, left < edge else { return (center, 1) }
        let moved = M.mix(left, min(edge, max(layout.width - 40 - width, 40)), near)
        return (moved + width / 2, 1 - near * M.step(0, 60, edge - moved - (1 - near) * (edge - left)))
    }

    /// The label goes on the side the next flight does not take, or it would cover the plane.
    private func leavesDownward(_ leg: FlightFilmPlan.Leg, camera: FlightFilmCamera) -> Bool {
        let from = plan.places[leg.from].point
        let on = M.slerp(from, plan.places[leg.to].point, 0.12)
        return camera.project(on).y > camera.project(from).y
    }

    private func note(forDay day: Double) -> String? {
        plan.options.showsArrivalDates ? date(day) : nil
    }

    private func text(for place: FlightFilmPlan.Place) -> String {
        switch plan.options.placeNames {
        case .code: return place.code ?? place.name
        case .both:
            guard let code = place.code, code != place.name else { return place.name }
            return FlightFilmCopyKey.placeWithCode.text(["name": place.name, "code": code])
        case .city, .none: return place.name
        }
    }

    func flag(for place: FlightFilmPlan.Place) -> String? {
        flag(forCountry: place.countryCode)
    }

    private func flag(forCountry code: String?) -> String? {
        guard plan.options.showsFlags, let code, code.count == 2 else { return nil }
        var flag = ""
        for letter in code.unicodeScalars {
            guard ("A"..."Z").contains(letter), let scalar = Unicode.Scalar(0x1F1A5 + letter.value) else { return nil }
            flag.unicodeScalars.append(scalar)
        }
        return flag
    }

    func pillWidth(_ text: String, note: String?, hasFlag: Bool, size: Double) -> Double {
        let name = line(text, style.pillFace, isBold: true, 38 * size).width
        let noteWidth = note.map { line($0, style.pillFace, isBold: false, 28 * size).width + 16 * size } ?? 0
        return name + noteWidth + (hasFlag ? 54 * size : 0) + 52 * size
    }

    /// `anchor`: the airport a thin line joins it to.
    func paintPill(
        _ text: String, note: String?, flag: String?, alpha: Double, center: Double, top: Double, anchor: CGPoint?,
        size: Double, in context: CGContext
    ) {
        guard alpha > 0.01 else { return }
        let width = pillWidth(text, note: note, hasFlag: flag != nil, size: size)
        let height = 74 * size
        let x = M.clamp(center - width / 2, 40, max(layout.width - 40 - width, 40))
        context.saveGState()
        context.setAlpha(alpha)
        context.setLineWidth(2)
        if let anchor {
            context.setStrokeColor(color(style.ink, 0.55))
            context.move(to: anchor)
            context.addLine(to: CGPoint(x: M.clamp(anchor.x, x + height / 2, max(x + width - height / 2, x + height / 2)),
                                        y: anchor.y < top ? top : top + height))
            context.strokePath()
        }
        let shape = CGPath(roundedRect: CGRect(x: x, y: top, width: width, height: height), cornerWidth: height / 2, cornerHeight: height / 2, transform: nil)
        context.addPath(shape)
        context.setFillColor(color(style.pill))
        context.fillPath()
        context.addPath(shape)
        context.setStrokeColor(color(style.pillEdge))
        context.strokePath()

        var left = x + 26 * size
        let middle = top + height / 2
        if let flag {
            let mark = line(flag, style.pillFace, isBold: false, 36 * size / style.pillFace.scale)
            draw(mark, x: left, baseline: middle + 13 * size, style.ink, in: context)
            left += 54 * size
        }
        let name = line(text, style.pillFace, isBold: true, 38 * size)
        draw(name, x: left, baseline: middle + name.capHeight / 2, style.pillText, in: context)
        if let note {
            let small = line(note, style.pillFace, isBold: false, 28 * size)
            draw(small, x: left + name.width + 16 * size, baseline: middle + small.capHeight / 2, style.pillNote, in: context)
        }
        context.restoreGState()
    }

    // MARK: The last picture

    private struct FinaleLabel {
        var place: Int
        var dx: Double
        /// From the airport to the top of the label.
        var dy: Double
    }

    private static let finaleLabelSize = 0.72

    /// Chosen once for the whole ending: the globe is still turning, and a label that jumped
    /// to the other side of its airport would be worse than one that is not there.
    private func makeFinaleLabels() -> [FinaleLabel] {
        guard plan.options.placeNames != .none else { return [] }
        var visits: [Int: Int] = [plan.legs[0].from: 1]
        for leg in plan.legs where leg.kind == .flight && !leg.isPassedThrough { visits[leg.to, default: 0] += 1 }
        let ranked = visits.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        let length = plan.duration - plan.finaleStart
        let cameras = [0.3, 0.55, 0.8, 1].map { plan.camera(at: plan.finaleStart + length * $0) }
        let size = Self.finaleLabelSize
        let height = 74 * size
        // The list of places keeps its room; a name has to find its own.
        let names = list.map { $0.frame(at: plan.duration).insetBy(dx: -12, dy: -12) }
        var taken: [[CGRect]] = Array(repeating: names.map { [$0] } ?? [], count: cameras.count)
        // A name never sits on another airport's dot: it would read as that airport's name.
        let dots = cameras.map { camera in
            ranked.compactMap { place -> (Int, CGPoint)? in
                let spot = plan.places[place].point * 1.001
                guard camera.sees(spot) else { return nil }
                let at = camera.project(spot)
                return (place, CGPoint(x: at.x, y: at.y))
            }
        }
        var result: [FinaleLabel] = []
        for place in ranked where result.count < 7 {
            let spot = plan.places[place].point * 1.001
            // In sight for the end; one the globe is still turning toward fades in with it.
            guard cameras.suffix(2).allSatisfy({ $0.facing(spot) > 0.1 }) else { continue }
            let isSeen = cameras.map { $0.facing(spot) > 0.02 }
            let width = pillWidth(text(for: plan.places[place]), note: nil, hasFlag: flag(for: plan.places[place]) != nil, size: size)
            func boxes(_ dx: Double, _ dy: Double) -> [CGRect] {
                cameras.map { camera in
                    let at = camera.project(spot)
                    let x = M.clamp(at.x + dx - width / 2, 40, max(layout.width - 40 - width, 40))
                    return CGRect(x: x - 8, y: at.y + dy - 8, width: width + 16, height: height + 16)
                }
            }
            let side = width / 2 + 26
            let options: [(Double, Double)] = [
                (0, -72 - height), (0, 60), (-side * 0.6, -60 - height), (side * 0.6, -60 - height), (-side * 0.6, 50), (side * 0.6, 50),
                (side, -height / 2), (-side, -height / 2), (0, -138 - height), (0, 120),
                // Farther out, for airports close together.
                (side + 60, -height / 2 - 50), (-side - 60, -height / 2 - 50), (side + 60, -height / 2 + 50), (-side - 60, -height / 2 + 50),
                (-side, -138 - height), (side, -138 - height), (-side, 120), (side, 120), (0, -210 - height), (0, 190),
            ]
            let bounds = CGRect(x: 0, y: layout.labelTop * 0.6, width: layout.width, height: max(wordsTop(at: plan.duration) - 40 - layout.labelTop * 0.6, 1))
            let chosen = options.first { option in
                let mine = boxes(option.0, option.1)
                return mine.indices.allSatisfy { index in
                    guard isSeen[index] else { return true }
                    // While the camera is still pulling back, a label too low is only faded.
                    let fitsHeight = index == 0 || layout.wordsAtSide || (mine[index].minY >= bounds.minY && mine[index].maxY <= bounds.maxY)
                    return fitsHeight && !taken[index].contains { $0.intersects(mine[index]) }
                        && !dots[index].contains { $0.0 != place && mine[index].insetBy(dx: -4, dy: -4).contains($0.1) }
                }
            }
            guard let chosen else { continue }
            for (index, box) in boxes(chosen.0, chosen.1).enumerated() where isSeen[index] { taken[index].append(box) }
            result.append(FinaleLabel(place: place, dx: chosen.0, dy: chosen.1))
        }
        return result
    }

    private func paintFinaleLabels(at time: Double, camera: FlightFilmCamera, in context: CGContext) {
        let length = plan.duration - plan.finaleStart
        let shown = M.step(plan.finaleStart + length * 0.27, plan.finaleStart + length * 0.38, time)
        guard shown > 0 else { return }
        for label in finaleLabels {
            let place = plan.places[label.place]
            let spot = place.point * 1.001
            guard camera.sees(spot) else { continue }
            let at = camera.project(spot)
            let isBelow = label.dy > 0
            let isBeside = abs(label.dy + 37 * Self.finaleLabelSize) < 1
            let anchor = isBeside ? CGPoint(x: at.x + (label.dx > 0 ? 9 : -9), y: at.y) : CGPoint(x: at.x, y: at.y + (isBelow ? 9 : -9))
            paintPill(text(for: place), note: nil, flag: flag(for: place),
                      alpha: shown * M.step(0.02, 0.12, camera.facing(spot)) * clearOfNumbers(at.y + label.dy + 74 * Self.finaleLabelSize, at: time),
                      center: at.x + label.dx, top: at.y + label.dy, anchor: anchor, size: Self.finaleLabelSize, in: context)
        }
    }

    // MARK: Words

    /// The rows of numbers in points of the block's own scale, stacked from the bottom of
    /// the full block, so a video with fewer rows shows more of the globe.
    private struct Block {
        var dateLine: Double?
        /// One baseline, or two for both units.
        var distanceLines: [Double] = []
        var distanceSize = 158.0
        var countsLine: Double?
        var bar: Double?
        var captionLine: Double?
        var hasRows: Bool { dateLine != nil || !distanceLines.isEmpty || countsLine != nil || bar != nil || captionLine != nil }
        /// Top of the first row in design points; the bottom of the picture without rows.
        var top: Double

        init(plan: FlightFilmPlan, units: YearReviewUnits) {
            let options = plan.options
            var y = 356.0
            var first = y
            if options.showsFinale, options.showsCredit || options.showsDistance {
                captionLine = y
                first = y - 34
            } else {
                y += 40
            }
            y -= 104
            if options.showsYearBar {
                bar = y
                first = y - 12
                y -= 66
            } else {
                // The counts drop to where the bar's letters were.
                y += 34
            }
            if options.showsCounts || (options.showsMilestones && !plan.milestones.isEmpty) {
                countsLine = y
                first = y - 42
                y -= 68
            }
            if options.showsDistance {
                if units.showsBoth {
                    distanceSize = 118
                    distanceLines = [y - 108, y]
                } else {
                    distanceLines = [y]
                }
                first = distanceLines[0] - distanceSize * 0.74
                y = distanceLines[0] - (units.showsBoth ? 108 : 138)
            }
            if options.showsDate {
                dateLine = y
                first = y - 34
            }
            top = plan.layout.wordsTop + first * plan.layout.wordsScale
            if !hasRows { top = plan.layout.height }
        }
    }

    /// Darkens (or on paper lightens) the picture behind the words.
    private func paintShade(at time: Double, in context: CGContext) {
        paintListShade(at: time, in: context)
        // Without words only the title needs it, and it goes with the title.
        let strength = hasWordsBelow ? 1 : plan.options.showsTitle ? titleOpacity(at: time) : 0
        guard strength > 0, let gradient = gradient([style.shade.opacity(0), style.shade.opacity(strength)], [0, 1]) else { return }
        if layout.wordsAtSide {
            context.drawLinearGradient(gradient, start: CGPoint(x: 1000, y: 0), end: CGPoint(x: 350, y: 0),
                                       options: [.drawsAfterEndLocation])
        } else {
            let edge = hasWordsBelow ? wordsTop(at: time) + 54 * layout.wordsScale : layout.wordsTop
            // Route by route, the end of the flight can be just above the numbers.
            let (above, below) = route == nil ? (300.0, 110.0) : (190.0, 30.0)
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: edge - above * layout.wordsScale),
                                       end: CGPoint(x: 0, y: edge + below * layout.wordsScale), options: [.drawsAfterEndLocation])
        }
    }

    /// A soft dark (on paper light) patch behind the names, thinning out toward the globe.
    private func paintListShade(at time: Double, in context: CGContext) {
        guard let list, !list.isAtBottom, !layout.wordsAtSide else { return }
        let shown = M.step(plan.opening - 0.5, plan.opening, time)
        let names = list.frame(at: time)
        guard shown > 0, names.height > 0,
              let gradient = gradient([style.shade.opacity(shown * 0.95), style.shade.opacity(shown * 0.8), style.shade.opacity(0)], [0, 0.45, 1]) else { return }
        context.saveGState()
        context.translateBy(x: 0, y: names.midY)
        context.scaleBy(x: names.maxX * 1.45, y: names.height / 2 * 1.35 + 110)
        context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        context.restoreGState()
    }

    private func paintPlaceList(at time: Double, in context: CGContext, scale: Double) {
        guard let list else { return }
        let shown = M.step(plan.opening - 0.5, plan.opening, time)
        guard shown > 0 else { return }
        let face = style.pillFace
        context.saveGState()
        // An edge of the shade's color keeps the letters apart from routes and city lights.
        context.setShadow(offset: .zero, blur: 9 * scale, color: color(style.shade, 1.2))
        for mark in list.marks(at: time) where mark.opacity > 0.01 {
            let spot = mark.spot
            let listing = spot.id == FlightFilmPlaceList.more ? nil : plan.listings[spot.id]
            let isCountry = listing?.kind == .country
            let name = line(spot.text, face, isBold: isCountry, list.size)
            let baseline = spot.y + list.rowHeight / 2 + name.capHeight / 2
            var x = spot.x
            context.setAlpha(shown * mark.opacity)
            if spot.hasDot {
                draw(line("·", face, isBold: true, list.size), x: x - list.size * 0.78, baseline: baseline, style.ink.opacity(0.6), in: context)
            }
            if isCountry, list.hasFlags {
                if let flag = flag(forCountry: listing?.countryCode) {
                    draw(line(flag, face, isBold: false, list.size * 0.95 / face.scale), x: x, baseline: baseline + list.size * 0.02, style.ink, in: context)
                }
                x += list.flagWidth
            }
            let settled = listing == nil ? style.ink.opacity(0.6) : isCountry || plan.options.placeList != .both ? style.ink : style.ink.opacity(0.82)
            draw(name, x: x, baseline: baseline, settled.mixed(with: style.accent, mark.isNew), in: context)
        }
        context.restoreGState()
    }

    private func titleOpacity(at time: Double) -> Double {
        let pace = plan.opening / 2.6
        return M.step(0.15 * pace, 0.6 * pace, time) * (1 - M.step(plan.opening - 1.0 * pace, plan.opening - 0.45 * pace, time))
    }

    var customTitle: String? {
        let title = plan.options.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    /// The year in big figures over the fall from space.
    private func paintTitle(at time: Double, in context: CGContext, scale: Double) {
        let shown = titleOpacity(at: time)
        guard shown > 0 else { return }
        let size = layout.wordsScale
        let face = style.titleFace
        let widest = min(layout.width - 2 * FlightFilmLayout.margin, 912)
        context.saveGState()
        context.setAlpha(shown)

        let words = customTitle ?? FlightFilmCopyKey.title.text()
        var small = line(face.usesCapitals ? words.localizedUppercase : words, face, isBold: false, 44 * size, spacing: face.usesCapitals ? 10 * size : 2)
        if small.width > widest {
            small = line(words, face, isBold: false, 44 * size * max(widest / small.width, 0.45), spacing: face.usesCapitals ? 3 * size : 0)
        }
        draw(small, x: layout.titleCenter - small.width / 2, baseline: layout.titleBaseline - 255 * size, style.ink, in: context)

        let year = line(String(plan.year), face, isBold: true, 290 * size, spacing: face.usesCapitals ? -8 * size : 0)
        let left = layout.titleCenter - year.width / 2
        if style.isGlowLight {
            context.saveGState()
            let glow = style.route(at: 120, of: plan.daysInYear)
            context.setShadow(offset: .zero, blur: 50 * scale * size, color: color(glow, 0.7 * style.glow))
            draw(year, x: left, baseline: layout.titleBaseline, glow, in: context)
            context.restoreGState()
        }
        let colors = style.routes.count > 1 ? style.routes : [style.routes[0], style.routes[0]]
        context.saveGState()
        // `CTLineDraw` puts the graphics state back, a clip from its text too, so the
        // figures' own outlines are the clip.
        context.addPath(outline(of: year, x: left, baseline: layout.titleBaseline))
        context.clip()
        if let gradient = gradient(colors, colors.indices.map { Double($0) / Double(colors.count - 1) }) {
            context.drawLinearGradient(gradient, start: CGPoint(x: layout.titleCenter - 340 * size, y: 0),
                                       end: CGPoint(x: layout.titleCenter + 340 * size, y: 0),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.restoreGState()
        context.restoreGState()
    }

    private func paintNumbers(_ readout: FlightFilmPlan.Readout, at time: Double, in context: CGContext) {
        let shown = M.step(plan.opening - 0.5, plan.opening, time)
        guard shown > 0, block.hasRows else { return }
        let finale = readout.finale
        let width = layout.wordsWidth / layout.wordsScale
        context.saveGState()
        context.translateBy(x: FlightFilmLayout.margin, y: layout.wordsTop)
        context.scaleBy(x: layout.wordsScale, y: layout.wordsScale)
        context.setAlpha(shown)

        if let baseline = block.dateLine {
            let text: String
            if finale > 0 {
                text = customTitle ?? FlightFilmCopyKey.finaleTitle.text(["year": String(plan.year)]).localizedUppercase
            } else {
                text = date(readout.dateDay)
            }
            var words = line(text, style.numberFace, isBold: true, 40, spacing: 3)
            if words.width > width { words = line(text, style.numberFace, isBold: true, 40 * width / words.width, spacing: 1) }
            draw(words, x: 0, baseline: baseline, style.route(at: readout.dateDay, of: plan.daysInYear), in: context)
        }
        for (part, baseline) in zip(YearReviewFormat.distanceParts(wholeMeters(readout.meters), units), block.distanceLines) {
            var size = block.distanceSize
            var number = line(part.number, style.numberFace, isBold: true, size, spacing: -5 * size / 158)
            let unitWidth = line(part.unit, style.numberFace, isBold: true, size * 0.367).width + 10
            if number.width + unitWidth > width {
                size *= width / (number.width + unitWidth)
                number = line(part.number, style.numberFace, isBold: true, size, spacing: -5 * size / 158)
            }
            draw(number, x: -6, baseline: baseline, style.ink, in: context)
            draw(line(part.unit, style.numberFace, isBold: true, size * 0.367), x: number.width + 10, baseline: baseline, style.accent, in: context)
        }
        if let baseline = block.countsLine {
            let milestone = readout.milestone
            // The two lines share a place: one is gone before the other comes.
            let turn = milestone?.opacity ?? 0
            if plan.options.showsCounts, turn < 0.5 {
                context.setAlpha(shown * (1 - turn * 2))
                var words = line(countsText(readout), style.textFace, isBold: false, 42)
                if words.width > width { words = line(countsText(readout), style.textFace, isBold: false, 42 * width / words.width) }
                draw(words, x: 0, baseline: baseline, style.ink.opacity(0.92), in: context)
            }
            if let milestone, turn > 0.5 {
                context.setAlpha(shown * (turn * 2 - 1))
                draw(line(lapText(milestone.laps), style.textFace, isBold: true, 42), x: 0, baseline: baseline, style.accent, in: context)
            }
            context.setAlpha(shown)
        }
        if let top = block.bar { paintYearBar(readout, at: time, top: top, width: width, in: context) }
        if let baseline = block.captionLine, finale > 0 {
            let length = plan.duration - plan.finaleStart
            context.setAlpha(M.step(plan.finaleStart + length * 0.21, plan.finaleStart + length * 0.32, time))
            draw(line(captionText, style.textFace, isBold: false, 34), x: 0, baseline: baseline, style.ink.opacity(0.75), in: context)
        }
        context.restoreGState()
    }

    /// The last line of the ending.
    var captionText: String {
        var parts: [String] = []
        let laps = plan.totalMeters / FlightFilmPlan.earthMeters
        if plan.options.showsDistance, laps >= 0.1 { parts.append(FlightFilmCopyKey.laps.text(["times": YearReviewFormat.times(laps)])) }
        if plan.options.showsCredit { parts.append(FlightFilmCopyKey.credit.text()) }
        return parts.joined(separator: FlightFilmCopyKey.separator.text())
    }

    /// Rounded to the unit, so a short start does not flicker between "9.9" and "10".
    func wholeMeters(_ meters: Double) -> Double {
        guard !units.showsBoth else { return meters < 16_100 ? 0 : meters }
        return (meters / units.metersPerUnit).rounded() < 10 ? 0 : meters
    }

    private func paintYearBar(_ readout: FlightFilmPlan.Readout, at time: Double, top: Double, width: Double, in context: CGContext) {
        let days = plan.daysInYear
        // The finale runs the year to its end; a video of a few months stops there.
        let last = plan.options.lastMonth < 12 ? readout.day : days - 6
        let day = readout.finale > 0 ? M.mix(readout.day, max(last, readout.day), readout.finale) : readout.day
        func x(_ day: Double) -> Double { M.clamp(day / days) * width }
        let track = CGRect(x: 0, y: top, width: width, height: 8)
        context.addPath(CGPath(roundedRect: track, cornerWidth: 4, cornerHeight: 4, transform: nil))
        context.setFillColor(color(style.ink, 0.16))
        context.fillPath()

        let done = CGRect(x: 0, y: top, width: max(x(day), 8), height: 8)
        fill(CGPath(roundedRect: done, cornerWidth: 4, cornerHeight: 4, transform: nil), from: .zero, to: CGPoint(x: width, y: 0),
             (0...12).map { style.route(at: Double($0) / 12 * days, of: days) }, (0...12).map { Double($0) / 12 }, in: context)
        let flown = plan.legs.filter { $0.kind == .flight }
        // Finer marks when there are many, or they run together into a block.
        let gap = (x(flown.last?.departureDay ?? 0) - x(flown.first?.departureDay ?? 0)) / Double(max(flown.count - 1, 1))
        let mark = flown.count > 12 ? M.clamp(gap * 0.4, 1.2, 3) : 3
        for leg in flown {
            let isFlown = time >= leg.start
            context.setFillColor(color(style.ink, isFlown ? 1 : 0.3))
            context.fill(CGRect(x: x(leg.departureDay) - mark / 2, y: top - (isFlown ? 12 : 7), width: mark, height: isFlown ? 32 : 22))
        }
        let head = CGPoint(x: x(day), y: top + 4)
        if style.isGlowLight {
            context.saveGState()
            context.setBlendMode(.plusLighter)
            light(at: head, radius: 34, style.route(at: day, of: days).opacity(0.75), in: context)
            context.restoreGState()
        }
        context.setFillColor(color(style.ink))
        context.fillEllipse(in: CGRect(center: head, radius: 11))
        let month = min(Int(day / days * 12), 11)
        for (index, initial) in monthInitials.enumerated() {
            let letter = line(initial, style.numberFace, isBold: false, 22)
            draw(letter, x: (Double(index) + 0.5) / 12 * width - letter.width / 2, baseline: top + 50,
                 style.ink.opacity(index == month ? 1 : 0.45), in: context)
        }
    }

    func countsText(_ readout: FlightFilmPlan.Readout) -> String {
        [
            FlightFilmCopyKey.counted(readout.flights, one: .flightsOne, other: .flightsOther),
            FlightFilmCopyKey.counted(readout.airports, one: .airportsOne, other: .airportsOther),
            FlightFilmCopyKey.counted(readout.countries, one: .countriesOne, other: .countriesOther),
        ].joined(separator: FlightFilmCopyKey.separator.text())
    }

    func lapText(_ laps: Int) -> String {
        switch laps {
        case 1: return FlightFilmCopyKey.lapOnce.text()
        case 2: return FlightFilmCopyKey.lapTwice.text()
        default: return FlightFilmCopyKey.lapTimes.text(["count": YearReviewFormat.count(laps)])
        }
    }

    /// "JAN 22", from days since January 1.
    func date(_ day: Double) -> String {
        dates.string(from: newYear.addingTimeInterval(day * 86_400)).localizedUppercase
    }

    // MARK: Drawing

    struct Line {
        var line: CTLine
        var width: Double
        var capHeight: Double
    }

    /// `isCounting`: figures of one width, so a centered number does not shiver as it runs.
    func line(_ text: String, _ face: FlightFilmStyle.Face, isBold: Bool, _ size: Double, spacing: Double = 0, isCounting: Bool = false) -> Line {
        let key = "\(isBold ? face.bold : face.regular) \(size * face.scale)\(isCounting ? " counting" : "")"
        let font = fonts[key] ?? (isCounting ? Self.evenFigures(Self.makeFont(face, isBold: isBold, size)) : Self.makeFont(face, isBold: isBold, size))
        fonts[key] = font
        return Self.makeLine(text, font, spacing: spacing)
    }

    private static func makeFont(_ face: FlightFilmStyle.Face, isBold: Bool, _ size: Double) -> CTFont {
        CTFontCreateWithName((isBold ? face.bold : face.regular) as CFString, size * face.scale, nil)
    }

    private static func evenFigures(_ font: CTFont) -> CTFont {
        let descriptor = CTFontDescriptorCreateCopyWithFeature(
            CTFontCopyFontDescriptor(font), kNumberSpacingType as CFNumber, kMonospacedNumbersSelector as CFNumber)
        return CTFontCreateCopyWithAttributes(font, 0, nil, descriptor)
    }

    private static func makeLine(_ text: String, _ font: CTFont, spacing: Double = 0) -> Line {
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            // The fill color is set on the context, so one line serves any color.
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        if spacing != 0 { attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = spacing }
        let made = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let width = CTLineGetTypographicBounds(made, nil, nil, nil) - spacing
        return Line(line: made, width: width, capHeight: CTFontGetCapHeight(font))
    }

    func draw(_ line: Line,x: Double, baseline: Double, _ tint: FlightFilmColor, in context: CGContext) {
        context.setFillColor(color(tint))
        // The picture's y runs down; letters' runs up.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line.line, context)
    }

    /// The letters' shapes where `draw` would put them.
    private func outline(of line: Line, x: Double, baseline: Double) -> CGPath {
        let path = CGMutablePath()
        for run in (CTLineGetGlyphRuns(line.line) as? [CTRun]) ?? [] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName] else { continue }
            let font = value as! CTFont
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &places)
            for (glyph, place) in zip(glyphs, places) {
                let transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x + place.x, ty: baseline - place.y)
                if let shape = CTFontCreatePathForGlyph(font, glyph, nil) { path.addPath(shape, transform: transform) }
            }
        }
        return path
    }

    func color(_ color: FlightFilmColor,_ alpha: Double = 1) -> CGColor {
        CGColor(colorSpace: space, components: [CGFloat(color.red), CGFloat(color.green), CGFloat(color.blue), CGFloat(M.clamp(color.alpha * alpha))])
            ?? CGColor(gray: 1, alpha: M.clamp(color.alpha * alpha))
    }

    func gradient(_ colors: [FlightFilmColor], _ places: [Double]) -> CGGradient? {
        CGGradient(colorsSpace: space, colors: colors.map { color($0) } as CFArray, locations: places.map { CGFloat($0) })
    }

    func fill(_ path: CGPath, from: CGPoint, to: CGPoint, _ colors: [FlightFilmColor], _ places: [Double], in context: CGContext) {
        guard let gradient = gradient(colors, places) else { return }
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }
}

private extension CGRect {
    init(center: CGPoint, radius: CGFloat) {
        self.init(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }
}
