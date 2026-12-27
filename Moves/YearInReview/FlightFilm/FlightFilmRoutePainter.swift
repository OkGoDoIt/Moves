import CoreGraphics
import CoreText
import Foundation

/// The words of "Route by route": where the flight goes in large type above the route, and
/// how far below it. Everything on the globe itself is shared with the other layout.
extension FlightFilmPainter {
    private typealias M = FlightFilmMath
    typealias Headline = FlightFilmPlan.Headline

    /// The rows under the route in points of their own scale, stacked from the bottom like
    /// the other layout's, so fewer rows leave more of the globe.
    struct RouteRows {
        /// This flight's distance; at times once around the Earth, and the title at the end.
        var gainLine: Double?
        /// One baseline, or two for both units.
        var totalLines: [Double] = []
        var totalSize = 138.0
        var dashes: Double?
        /// Only at the end.
        var countsLine: Double?
        var captionLine: Double?
        /// Of the first row, in design points; the bottom of the picture without rows.
        var top: Double

        var hasRows: Bool { gainLine != nil || !totalLines.isEmpty || dashes != nil }

        init(plan: FlightFilmPlan, units: YearReviewUnits, route: FlightFilmRouteLayout) {
            let options = plan.options
            var y = 352.0
            if options.showsFinale, options.showsCredit || options.showsDistance { captionLine = y } else { y += 30 }
            y -= 56
            if options.showsFinale, options.showsCounts { countsLine = y } else { y += 30 }
            y -= 66
            var first = y
            if options.showsYearBar {
                dashes = y
                first = y - 6
                y -= 58
            } else {
                y += 6
            }
            if options.showsDistance {
                if units.showsBoth {
                    totalSize = 100
                    totalLines = [y - 96, y]
                } else {
                    totalLines = [y]
                }
                first = totalLines[0] - totalSize * 0.72
                y = first - 30
            }
            if options.showsDistance || (options.showsMilestones && !plan.milestones.isEmpty) || (options.showsFinale && options.showsDate) {
                gainLine = y
                first = y - 38
            }
            top = route.numbersTop + first * route.numbersScale
            if !hasRows { top = plan.layout.height }
        }
    }

    /// A headline's words at the size they fit in.
    struct HeadlineType {
        var lines: [String]
        var size: Double
        var flag: String?
        var width: Double
    }

    // MARK: The headline

    func headlineType(_ headline: Headline, _ route: FlightFilmRouteLayout) -> HeadlineType {
        if let known = headlineTypes[headline.first] { return known }
        let place = plan.places[headline.to]
        let name = plan.options.placeNames == .code ? place.code ?? place.name : place.name
        let flag = flag(for: place)
        func width(_ text: String, _ size: Double) -> Double { line(text, style.numberFace, isBold: true, size, spacing: Self.tightness * size).width }
        /// The flag and the space after it, for type of this size.
        func lead(_ size: Double) -> Double { flag == nil ? 0 : size * Self.flagLead }

        let full = FlightFilmRouteLayout.citySize * route.scale
        let one = min(full, full * route.widest / (width(name, full) + lead(full)))
        var type = HeadlineType(lines: [name], size: one, flag: flag, width: route.widest)
        if one < full * 0.72, let (first, second) = Self.halves(name) {
            let most = full * 0.8
            let longest = max(width(first, most), width(second, most)) + lead(most)
            let two = min(most, most * route.widest / longest)
            if two > one * 1.12 { type = HeadlineType(lines: [first, second], size: two, flag: flag, width: route.widest) }
        }
        type.width = (type.lines.map { width($0, type.size) }.max() ?? 0) + lead(type.size)
        headlineTypes[headline.first] = type
        return type
    }

    private static let tightness = -0.022
    private static let flagLead = 1.16

    /// The name in two parts of about the same length; a hyphen stays on the first line.
    private static func halves(_ name: String) -> (String, String)? {
        let breaks = name.indices.filter { name[$0] == " " || name[$0] == "-" }
        guard let best = breaks.min(by: {
            abs(name.distance(from: name.startIndex, to: $0) * 2 - name.count) < abs(name.distance(from: name.startIndex, to: $1) * 2 - name.count)
        }) else { return nil }
        let after = name.index(after: best)
        guard best > name.startIndex, after < name.endIndex else { return nil }
        return (name[best] == "-" ? String(name[...best]) : String(name[..<best]), String(name[after...]))
    }

    /// Where the words above the route end.
    func headlineBottom(at time: Double, _ route: FlightFilmRouteLayout) -> Double {
        guard plan.options.placeNames != .none, let headline = plan.headline(at: time) else { return route.kickerLine + 14 }
        return codesLine(headlineType(headline, route), route) + (isSimple ? -44 : 14) * route.scale
    }

    /// The lowest any headline of this video reaches.
    func lowestHeadline(_ route: FlightFilmRouteLayout) -> Double {
        plan.headlines.map { headlineBottom(at: ($0.start + $0.end) / 2, route) }.max() ?? route.kickerLine
    }

    private func codesLine(_ type: HeadlineType, _ route: FlightFilmRouteLayout) -> Double {
        let city = FlightFilmRouteLayout.citySize * route.scale
        // Smaller letters hang from the same height, so the line under them moves up a bit.
        let last = route.cityLine - (city - type.size) * 0.7 + (type.lines.count > 1 ? type.size * 0.98 : 0)
        return last + (route.codesLine - route.cityLine)
    }

    private func start(_ width: Double, _ route: FlightFilmRouteLayout) -> Double { route.isLeading ? route.axis : route.axis - width / 2 }

    func paintHeadline(at time: Double, _ route: FlightFilmRouteLayout, in context: CGContext) {
        guard let headline = plan.headline(at: time) else { return }
        let shown = headline.opacity(at: time)
        guard shown > 0.01 else { return }
        context.saveGState()
        context.setAlpha(shown)
        paintKicker(headline, route, in: context)
        if plan.options.placeNames != .none {
            let type = headlineType(headline, route)
            paintCity(type, route, in: context)
            if !isSimple { paintCodes(headline, baseline: codesLine(type, route), route, in: context) }
        }
        context.restoreGState()
    }

    private func paintKicker(_ headline: Headline, _ route: FlightFilmRouteLayout, in context: CGContext) {
        let count = plan.legs.last?.flightsAfter ?? 0
        var parts: [String] = []
        if plan.options.showsDate { parts.append(date(headline.day)) }
        if plan.options.showsCounts {
            parts.append(headline.firstFlight == headline.lastFlight
                ? FlightFilmCopyKey.flightOf.text(["number": YearReviewFormat.count(headline.firstFlight), "count": YearReviewFormat.count(count)])
                : FlightFilmCopyKey.flightsOf.text(["first": YearReviewFormat.count(headline.firstFlight), "last": YearReviewFormat.count(headline.lastFlight),
                                                    "count": YearReviewFormat.count(count)]))
        }
        // Without the line of codes the layover is named here.
        if let note = note(headline), isSimple || plan.options.placeNames == .none { parts.append(note) }
        guard !parts.isEmpty else { return }
        let text = parts.joined(separator: FlightFilmCopyKey.separator.text()).localizedUppercase
        let size = FlightFilmRouteLayout.kickerSize * route.scale
        var words = line(text, style.numberFace, isBold: true, size, spacing: 4 * route.scale)
        if words.width > route.widest { words = line(text, style.numberFace, isBold: true, size * route.widest / words.width, spacing: 2 * route.scale) }
        draw(words, x: start(words.width, route), baseline: route.kickerLine, style.route(at: headline.day, of: plan.daysInYear), in: context)
    }

    private func paintCity(_ type: HeadlineType, _ route: FlightFilmRouteLayout, in context: CGContext) {
        let face = style.numberFace
        let left = start(type.width, route)
        let first = route.cityLine - (FlightFilmRouteLayout.citySize * route.scale - type.size) * 0.7
        let lead = type.flag == nil ? 0 : type.size * Self.flagLead
        let capital = line("H", face, isBold: true, type.size).capHeight
        if let flag = type.flag {
            // Beside the name, or beside the middle of its two lines.
            let mark = line(flag, face, isBold: false, type.size * 0.88 / face.scale)
            let middle = first - capital / 2 + Double(type.lines.count - 1) * type.size * 0.49
            draw(mark, x: left, baseline: middle + type.size * 0.31, style.ink, in: context)
        }
        for (index, text) in type.lines.enumerated() {
            let words = line(text, face, isBold: true, type.size, spacing: Self.tightness * type.size)
            // Two lines without a flag are centered on each other.
            let inset = route.isLeading || lead > 0 ? 0 : (type.width - words.width) / 2
            draw(words, x: left + lead + inset, baseline: first + Double(index) * type.size * 0.98, style.ink, in: context)
        }
    }

    private func note(_ headline: Headline) -> String? {
        switch headline.stop {
        case .stay: return nil
        case .layover: return FlightFilmCopyKey.layover.text()
        case .stopover: return FlightFilmCopyKey.stopover.text()
        }
    }

    /// "LIS → MEX": the codes, or the names where an airport has none.
    private func paintCodes(_ headline: Headline, baseline: Double, _ route: FlightFilmRouteLayout, in context: CGContext) {
        let from = plan.places[headline.from]
        let to = plan.places[headline.to]
        let hasCodes = from.code != nil && to.code != nil
        let ends = hasCodes ? (from.code ?? "", to.code ?? "") : (from.name, to.name)
        // The name of where it leaves from goes with its code when both are asked for.
        let origin = hasCodes && plan.options.placeNames == .both && from.name != from.code ? from.name : nil
        let note = note(headline)
        var size = FlightFilmRouteLayout.codeSize * route.scale

        func layout(_ size: Double) -> (origin: Line?, from: Line, to: Line, note: Line?, arrow: Double, gap: Double, width: Double) {
            let name = origin.map { line($0, style.textFace, isBold: false, size * 0.8) }
            let a = line(ends.0, style.numberFace, isBold: true, size, spacing: size * 0.03)
            let b = line(ends.1, style.numberFace, isBold: true, size, spacing: size * 0.03)
            let small = note.map { line($0, style.numberFace, isBold: true, size * 0.56, spacing: size * 0.06) }
            let arrow = size * 1.15
            let gap = size * 0.42
            let width = (name.map { $0.width + gap * 0.7 } ?? 0) + a.width + gap + arrow + gap + b.width + (small.map { $0.width + gap * 1.2 } ?? 0)
            return (name, a, b, small, arrow, gap, width)
        }
        var parts = layout(size)
        if !hasCodes, parts.width > route.widest * 1.5 {
            // Two long names would be too small to read, and where it goes is already above.
            let text = FlightFilmCopyKey.fromPlace.text(["place": from.name]) + (note.map { FlightFilmCopyKey.separator.text() + $0 } ?? "")
            var words = line(text, style.numberFace, isBold: true, size * 0.8)
            if words.width > route.widest { words = line(text, style.numberFace, isBold: true, size * 0.8 * route.widest / words.width) }
            draw(words, x: start(words.width, route), baseline: baseline, style.ink.opacity(0.86), in: context)
            return
        }
        if parts.width > route.widest {
            size *= route.widest / parts.width
            parts = layout(size)
        }
        var x = start(parts.width, route)
        let tint = style.ink.opacity(0.86)
        if let name = parts.origin {
            draw(name, x: x, baseline: baseline, tint, in: context)
            x += name.width + parts.gap * 0.7
        }
        draw(parts.from, x: x, baseline: baseline, tint, in: context)
        x += parts.from.width + parts.gap
        // Drawn, not typed: half the faces have no arrow.
        let middle = baseline - parts.from.capHeight / 2
        let head = size * 0.24
        context.setStrokeColor(color(style.accent))
        context.setLineWidth(size * 0.09)
        context.move(to: CGPoint(x: x, y: middle))
        context.addLine(to: CGPoint(x: x + parts.arrow, y: middle))
        context.move(to: CGPoint(x: x + parts.arrow - head, y: middle - head))
        context.addLine(to: CGPoint(x: x + parts.arrow, y: middle))
        context.addLine(to: CGPoint(x: x + parts.arrow - head, y: middle + head))
        context.strokePath()
        x += parts.arrow + parts.gap
        draw(parts.to, x: x, baseline: baseline, tint, in: context)
        x += parts.to.width + parts.gap * 1.2
        if let small = parts.note { draw(small, x: x, baseline: middle + small.capHeight / 2, style.accent, in: context) }
    }

    /// Darkens (or on paper lightens) the picture behind the words above.
    func paintHeadlineShade(at time: Double, _ route: FlightFilmRouteLayout, in context: CGContext) {
        // Beside the globe the shade of the numbers covers both.
        guard !layout.wordsAtSide, let first = plan.headlines.first, let last = plan.headlines.last else { return }
        let shown = min(M.step(first.start, first.start + 0.4, time), 1 - M.step(last.end - 0.3, last.end + 0.2, time))
        guard shown > 0, let gradient = gradient([style.shade.opacity(shown), style.shade.opacity(shown), style.shade.opacity(0)], [0, 0.72, 1]) else { return }
        // Reaches lower for a name on two lines, and only while that is there.
        var bottom = route.codesLine + 14 * route.scale
        if let headline = plan.headline(at: time) { bottom += max(headlineBottom(at: time, route) - bottom, 0) * headline.opacity(at: time) }
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: bottom + 80 * route.scale), options: [])
    }

    // MARK: On the globe

    /// The codes at the two ends of the flight; the rest of the names are in the headline.
    func paintTags(at time: Double, camera: FlightFilmCamera, _ route: FlightFilmRouteLayout, in context: CGContext) {
        guard plan.options.placeNames != .none, !isSimple, let headline = plan.headline(at: time) else { return }
        let shown = headline.opacity(at: time)
        let ends = [headline.from, headline.to]
        guard shown > 0.01 else { return }
        let spots = ends.map { plan.places[$0].point * 1.001 }
        let points = spots.map { camera.project($0) }
        let bottom = layout.wordsAtSide ? layout.height : labelBottom(at: time)
        let size = Self.tagSize * max(route.scale, 0.86)
        for index in ends.indices {
            let place = plan.places[ends[index]]
            guard let code = place.code, camera.sees(spots[index]) else { continue }
            let text = plan.options.placeNames == .code || code.count <= 4 ? code : place.name
            // A flight that lands on another day says so where it lands.
            let landing = plan.legs[headline.last].arrivalDay
            let isLater = landing.rounded(.down) != headline.day.rounded(.down) || !plan.options.showsDate
            let note = index == 1 && plan.options.showsArrivalDates && isLater ? date(landing) : nil
            let width = pillWidth(text, note: note, hasFlag: false, size: size)
            let height = 74 * size
            let side = tagSide(headline, end: index, width: width, height: height, route)
            let x = points[index].x + side.x * (width / 2 + Self.tagGap)
            let y = points[index].y + side.y * (height / 2 + Self.tagGap)
            let inside = M.step(-20, 30, points[index].x) * (1 - M.step(layout.width - 30, layout.width + 20, points[index].x))
            let clear = layout.wordsAtSide ? M.step(route.axis + route.widest - 20, route.axis + route.widest + 30, x - width / 2)
                : M.step(headlineBottom(at: time, route) - 6, headlineBottom(at: time, route) + 14, y - height / 2)
            paintPill(text, note: note, flag: nil, alpha: shown * inside * clear * (1 - M.step(bottom - 6, bottom + 20, y + height / 2)),
                      center: x, top: y - height / 2, anchor: nil, size: size, in: context)
        }
    }

    static let tagSize = 0.68
    private static let tagGap = 24.0

    /// Which way from its airport a tag goes, chosen once for a flight so it never jumps:
    /// beyond the end of the route, where neither the line nor the plane goes, or beside the
    /// airport when there are words or the edge of the picture beyond it.
    private func tagSide(_ headline: Headline, end index: Int, width: Double, height: Double, _ route: FlightFilmRouteLayout) -> CGPoint {
        let key = headline.first * 2 + index
        if let known = tagSides[key] { return known }
        let first = plan.legs[headline.first]
        let last = plan.legs[headline.last]
        // The origin as the flight gets going, the destination as it lands.
        let time = index == 0 ? M.mix(first.start, first.end, 0.6) : last.end
        let camera = plan.camera(at: time)
        let here = camera.project(plan.places[index == 0 ? headline.from : headline.to].point * 1.001)
        let there = camera.project(plan.places[index == 0 ? headline.to : headline.from].point * 1.001)
        let length = max(hypot(here.x - there.x, here.y - there.y), 1)
        let away = CGPoint(x: (here.x - there.x) / length, y: (here.y - there.y) / length)
        let outward: Double = away.x < 0 ? -1 : 1
        let vertical: Double = away.y < 0 ? -1 : 1
        let room = layout.wordsAtSide
            ? CGRect(x: route.axis + route.widest + 30, y: 20, width: layout.width - route.axis - route.widest - 50, height: layout.height - 40)
            : CGRect(x: 20, y: headlineBottom(at: time, route) + 14, width: layout.width - 40, height: labelBottom(at: time) - 6 - headlineBottom(at: time, route) - 14)
        // Back over the route only when there is nowhere else.
        let sides = [away, CGPoint(x: outward, y: 0), CGPoint(x: 0, y: vertical), CGPoint(x: 0, y: -vertical), CGPoint(x: -outward, y: 0)]
        let side = sides.first { side in
            room.contains(CGRect(x: here.x + side.x * (width / 2 + Self.tagGap) - width / 2, y: here.y + side.y * (height / 2 + Self.tagGap) - height / 2,
                                 width: width, height: height))
        } ?? away
        tagSides[key] = side
        return side
    }

    // MARK: The numbers

    func paintRouteNumbers(_ readout: FlightFilmPlan.Readout, at time: Double, rows: RouteRows, _ route: FlightFilmRouteLayout, in context: CGContext) {
        let shown = M.step(plan.opening - 0.5, plan.opening, time)
        guard shown > 0, rows.hasRows else { return }
        let finale = readout.finale
        let width = route.widest / route.numbersScale
        let length = plan.duration - plan.finaleStart
        context.saveGState()
        context.translateBy(x: route.axis, y: route.numbersTop)
        context.scaleBy(x: route.numbersScale, y: route.numbersScale)
        func left(_ width: Double) -> Double { route.isLeading ? 0 : -width / 2 }

        if let baseline = rows.gainLine {
            if finale > 0 {
                if plan.options.showsDate {
                    context.setAlpha(shown * finale)
                    let text = customTitle ?? FlightFilmCopyKey.finaleTitle.text(["year": String(plan.year)]).localizedUppercase
                    var words = line(text, style.numberFace, isBold: true, 42, spacing: 3)
                    if words.width > width { words = line(text, style.numberFace, isBold: true, 42 * width / words.width, spacing: 1) }
                    draw(words, x: left(words.width), baseline: baseline, style.route(at: readout.dateDay, of: plan.daysInYear), in: context)
                }
            } else {
                let turn = readout.milestone?.opacity ?? 0
                if let milestone = readout.milestone, turn > 0.5 {
                    context.setAlpha(shown * (turn * 2 - 1))
                    let words = line(lapText(milestone.laps), style.numberFace, isBold: true, 44)
                    draw(words, x: left(words.width), baseline: baseline, style.accent, in: context)
                } else if turn < 0.5, plan.options.showsDistance, let gain = gain(at: time) {
                    context.setAlpha(shown * gain.opacity * (1 - turn * 2))
                    let text = YearReviewFormat.distanceParts(wholeMeters(gain.meters), units)
                        .map { FlightFilmCopyKey.flightDistance.text(["number": $0.number, "unit": $0.unit]) }
                        .joined(separator: YearReviewCopyKey.formatUnitsJoiner.text())
                    let words = line(text, style.numberFace, isBold: true, 52, isCounting: true)
                    draw(words, x: left(words.width), baseline: baseline, style.accent, in: context)
                }
            }
        }
        context.setAlpha(shown)
        for (part, baseline) in zip(YearReviewFormat.distanceParts(wholeMeters(readout.meters), units), rows.totalLines) {
            var size = rows.totalSize
            func set(_ size: Double) -> (number: Line, unit: Line) {
                (line(part.number, style.numberFace, isBold: true, size, spacing: -0.03 * size, isCounting: true),
                 line(part.unit, style.numberFace, isBold: true, size * 0.36))
            }
            var words = set(size)
            let gap = 14.0
            if words.number.width + gap + words.unit.width > width {
                size *= width / (words.number.width + gap + words.unit.width)
                words = set(size)
            }
            let x = left(words.number.width + gap + words.unit.width)
            draw(words.number, x: x, baseline: baseline, style.ink, in: context)
            draw(words.unit, x: x + words.number.width + gap, baseline: baseline, style.accent, in: context)
        }
        if let top = rows.dashes { paintDashes(at: time, top: top, width: min(width, 700), left: left(min(width, 700)), in: context) }
        if let baseline = rows.countsLine, finale > 0 {
            context.setAlpha(finale)
            var words = line(countsText(readout), style.textFace, isBold: false, 40)
            if words.width > width { words = line(countsText(readout), style.textFace, isBold: false, 40 * width / words.width) }
            draw(words, x: left(words.width), baseline: baseline, style.ink.opacity(0.92), in: context)
        }
        if let baseline = rows.captionLine, finale > 0 {
            context.setAlpha(M.step(plan.finaleStart + length * 0.21, plan.finaleStart + length * 0.32, time))
            let words = line(captionText, style.textFace, isBold: false, 34)
            draw(words, x: left(words.width), baseline: baseline, style.ink.opacity(0.75), in: context)
        }
        context.restoreGState()
    }

    /// How far this flight has come. Nil in a video too fast to read it.
    private func gain(at time: Double) -> (meters: Double, opacity: Double)? {
        guard plan.secondsPerFlight >= FlightFilmPlan.shortestHeadline, let headline = plan.headline(at: time) else { return nil }
        let before = plan.legs[headline.first].metersBefore
        return (max(plan.readout(at: time).meters - before, 0), headline.opacity(at: time) * M.step(headline.start, headline.start + 0.3, time))
    }

    /// One dash for each flight: flown, under way, and to come. More flights than there is
    /// room for make one bar.
    private func paintDashes(at time: Double, top: Double, width: Double, left: Double, in context: CGContext) {
        let flights = plan.legs.filter { $0.kind == .flight }
        let step = min(width / Double(flights.count), 46)
        let gap = min(step * 0.34, 10)
        let height = 8.0
        guard step - gap >= 5 else {
            let track = CGRect(x: left, y: top - height / 2, width: width, height: height)
            context.addPath(CGPath(roundedRect: track, cornerWidth: height / 2, cornerHeight: height / 2, transform: nil))
            context.setFillColor(color(style.ink, 0.2))
            context.fillPath()
            let leg = plan.legs[plan.legIndex(at: time)]
            let done = time < plan.opening ? 0 : (Double(leg.flightsBefore) + (leg.kind == .flight ? plan.progress(of: leg, at: time) : 0)) / Double(flights.count)
            let bar = CGRect(x: left, y: top - height / 2, width: max(width * done, height), height: height)
            fill(CGPath(roundedRect: bar, cornerWidth: height / 2, cornerHeight: height / 2, transform: nil), from: CGPoint(x: left, y: 0), to: CGPoint(x: left + width, y: 0),
                 flights.map { style.route(at: $0.departureDay, of: plan.daysInYear) }, flights.indices.map { Double($0) / Double(max(flights.count - 1, 1)) }, in: context)
            return
        }
        let whole = step * Double(flights.count) - gap
        let first = left == 0 ? 0 : -whole / 2
        for (index, leg) in flights.enumerated() {
            let until = index + 1 < flights.count ? flights[index + 1].start : plan.finaleStart
            let live = min(M.step(leg.start - 0.1, leg.start + 0.1, time), 1 - M.step(until - 0.1, until + 0.1, time))
            let flown = M.step(leg.start - 0.1, leg.start + 0.1, time)
            let tint = style.ink.opacity(0.24).mixed(with: style.route(at: leg.departureDay, of: plan.daysInYear), flown).mixed(with: style.accent, live)
            let tall = height + 6 * live
            let dash = CGRect(x: first + Double(index) * step, y: top - tall / 2, width: step - gap, height: tall)
            let corner = min(tall, step - gap) / 2
            context.addPath(CGPath(roundedRect: dash, cornerWidth: corner, cornerHeight: corner, transform: nil))
            context.setFillColor(color(tint))
            context.fillPath()
        }
    }
}
