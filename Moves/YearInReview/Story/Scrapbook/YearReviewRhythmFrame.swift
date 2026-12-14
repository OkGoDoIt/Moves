import SwiftUI

/// Chapter 5: the shape of the year. Months as mountains always; the busiest hour and
/// the weekdays when enough of the year's travel is identified, otherwise the streak and
/// the active days; then the closer.
struct YearReviewRhythmFrame: View {
    var context: YearReviewStoryContext

    var body: some View {
        let model = YearReviewRhythmModel(stats: context.stats, units: context.units)
        return YearReviewScrapbookPage {
            YearReviewChapterHeader(
                number: 5, tint: .kraft,
                line1: YearReviewCopyKey.rhythmTitleLine1.text(), line2: YearReviewCopyKey.rhythmTitleLine2.text(),
                titleSize: 104, titleTop: 158, titleRotation: -2, labelTop: 82,
                brush: (x: 40, y: 270, width: 600, height: 70, seed: 12))
            YearReviewMonthMountains(model: model)
                .at(36, 400, rotate: 1.2)
            YearReviewTape(tint: .mint, width: 150)
                .at(440, 378, rotate: -4)
            middleRow(model)
            lowerBand(model)
            closer(model)
        }
    }

    @ViewBuilder
    private func middleRow(_ model: YearReviewRhythmModel) -> some View {
        if model.hasRhythm {
            YearReviewClockCard(model: model)
                .at(44, 880, rotate: -2)
            YearReviewWeekCard(model: model)
                .at(560, 900, rotate: 2.2)
        } else {
            YearReviewStreakCard(model: model)
                .at(44, 880, rotate: -2)
            YearReviewActiveDaysCard(model: model)
                .at(560, 900, rotate: 2.2)
        }
        YearReviewTape(tint: .pink, width: 130)
            .at(200, 860, rotate: 6)
        YearReviewTape(tint: .blue, width: 130)
            .at(740, 880, rotate: -5)
    }

    @ViewBuilder
    private func lowerBand(_ model: YearReviewRhythmModel) -> some View {
        if model.hasRhythm {
            HStack(alignment: .center, spacing: 14) {
                YearReviewIcon(name: .flame, size: 70, hex: YearReviewPalette.orangeRed, lineWidth: 4)
                YearReviewLine.number(model.streakNumber, 92)
                Text(model.streakLabel)
                    .font(YearReviewFont.hand(48))
                    .foregroundStyle(YearReviewPalette.inkColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .frame(width: 968, height: 92, alignment: .leading)
            .at(56, 1372)
            YearReviewStreakTicks(days: model.streakDays)
                .frame(width: 968, height: 70)
                .at(56, 1480)
            YearReviewLine.hand(model.activeLine, 34, color: YearReviewPalette.fadedInkColor, width: 520)
                .at(56, 1556)
        } else if let homeNumber = model.homeNumber {
            // The streak and active days are on the cards above; this row names home.
            HStack(alignment: .center, spacing: 14) {
                YearReviewIcon(name: .pin, size: 70, hex: YearReviewPalette.deepRed, lineWidth: 4)
                YearReviewLine.number(homeNumber, 92)
                Text(model.homeLabel)
                    .font(YearReviewFont.hand(48))
                    .foregroundStyle(YearReviewPalette.inkColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .frame(width: 968, height: 92, alignment: .leading)
            .at(56, 1420, rotate: -1)
        }
    }

    private func closer(_ model: YearReviewRhythmModel) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                YearReviewLine.marker(model.closerLine1, 96, lineHeight: 0.95, width: 520)
                YearReviewLine.marker(model.closerLine2, 96, lineHeight: 0.95, width: 520)
            }
            .at(40, 1640, rotate: -4)
            YearReviewNextYearList(model: model)
                .at(600, 1600, rotate: 3)
            YearReviewTape(tint: .kraft, width: 140)
                .at(740, 1580, rotate: -6)
        }
    }
}

// MARK: - Months

/// Ground distance by month as a watercolor mountain range, the tallest peak flagged.
struct YearReviewMonthMountains: View {
    var model: YearReviewRhythmModel

    static let size = CGSize(width: 1008, height: 430)
    private static let left: CGFloat = 70
    private static let right: CGFloat = 960
    private static let base: CGFloat = 340
    private static let top: CGFloat = 110

    static func points(_ heights: [Double]) -> [CGPoint] {
        heights.prefix(12).enumerated().map { index, value in
            CGPoint(x: left + CGFloat(index) * (right - left) / 11, y: base - CGFloat(value) * (base - top))
        }
    }

    var body: some View {
        let points = Self.points(model.monthHeights)
        return ZStack(alignment: .topLeading) {
            YearReviewCard(edge: .torn, seed: 6, shadowRadius: 12, shadowY: 14, shadowOpacity: 0.22)
                .frame(width: Self.size.width, height: Self.size.height)
            // Top left, unless the peak's words are there; then top right.
            if peakLabelFrame(points)?.intersects(CGRect(x: 30, y: 20, width: 420, height: 50)) == true {
                YearReviewLine.caps(model.monthsLabel, 26, color: YearReviewPalette.fadedInkColor, tracking: 2,
                                    width: 420, alignment: .trailing)
                    .at(Self.size.width - 40 - 420, 32)
            } else {
                YearReviewLine.caps(model.monthsLabel, 26, color: YearReviewPalette.fadedInkColor, tracking: 2, width: 420)
                    .at(40, 32)
            }
            YearReviewWash(shape: YearReviewRidgeShape(points: points, base: Self.base, closed: true),
                           hex: YearReviewPalette.mountain, edge: 3, opacity: 0.85)
                .frame(width: Self.size.width, height: Self.size.height)
            YearReviewSnowCaps(points: model.snowCaps.filter { $0 < points.count }.map { points[$0] })
                .fill(YearReviewPalette.cardColor.opacity(0.9))
                .frame(width: Self.size.width, height: Self.size.height)
            YearReviewRidgeShape(points: points, base: Self.base, closed: false)
                .stroke(YearReviewPalette.inkColor, style: StrokeStyle(lineWidth: 3.5, lineJoin: .round))
                .frame(width: Self.size.width, height: Self.size.height)
            letters(points)
            peak(points)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }

    private func letters(_ points: [CGPoint]) -> some View {
        ForEach(Array(points.enumerated()), id: \.offset) { index, point in
            let isPeak = index == model.peakMonth
            YearReviewLine(
                text: index < model.monthInitials.count ? model.monthInitials[index] : "",
                font: isPeak ? YearReviewFont.number(34) : YearReviewFont.caps(34),
                color: isPeak ? Color(yearReviewHex: YearReviewPalette.penRed) : YearReviewPalette.softInkColor,
                lineHeight: 38, width: 60, alignment: .center)
                .at(point.x - 30, Self.base + 22)
        }
    }

    /// Roughly where the peak's handwritten words land, as `peak` places them.
    private func peakLabelFrame(_ points: [CGPoint]) -> CGRect? {
        guard let month = model.peakMonth, month < points.count else { return nil }
        let spot = points[month]
        let width = min(YearReviewLabelPlacer.estimatedSize(of: model.peakLabel, fontSize: 44).width, 420)
        let top = max(spot.y - 96, 6)
        let left = spot.x > 470 ? spot.x - 18 - width : spot.x + 74
        return CGRect(x: left, y: top, width: width, height: 50)
    }

    @ViewBuilder
    private func peak(_ points: [CGPoint]) -> some View {
        if let month = model.peakMonth, month < points.count {
            let spot = points[month]
            YearReviewFlagShape(foot: spot)
                .stroke(YearReviewPalette.inkColor, lineWidth: 4)
                .frame(width: Self.size.width, height: Self.size.height)
            YearReviewFlagShape(foot: spot, pennantOnly: true)
                .fill(Color(yearReviewHex: YearReviewPalette.red))
                .frame(width: Self.size.width, height: Self.size.height)
            // The words go on whichever side of the pole has room.
            if spot.x > 470 {
                YearReviewLine.hand(model.peakLabel, 44, width: 420, alignment: .trailing)
                    .at(spot.x - 18 - 420, max(spot.y - 96, 6))
            } else {
                YearReviewLine.hand(model.peakLabel, 44, width: 420, alignment: .leading)
                    .at(spot.x + 74, max(spot.y - 96, 6))
            }
        } else {
            YearReviewLine.hand(model.monthsEmpty, 44, color: YearReviewPalette.fadedInkColor, width: 700, alignment: .center)
                .at(154, 180)
        }
    }
}

/// The smooth line through the monthly points; closed down to the base for the fill.
struct YearReviewRidgeShape: Shape {
    var points: [CGPoint]
    var base: CGFloat
    var closed: Bool

    func path(in rect: CGRect) -> Path {
        guard let first = points.first, let last = points.last, points.count >= 2 else { return Path() }
        let all = [CGPoint(x: first.x - 50, y: base)] + points + [CGPoint(x: last.x + 50, y: base)]
        var path = Path()
        path.move(to: all[0])
        for segment in YearReviewRhythmModel.smoothSegments(through: all, floor: base) {
            path.addCurve(to: segment.2, control1: segment.0, control2: segment.1)
        }
        if closed { path.closeSubpath() }
        let rough = path.yearReviewRough(frequency: 0.06, amplitude: 1.5, seed: 9, step: 8)
        return rough.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

struct YearReviewSnowCaps: Shape {
    var points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for point in points {
            let x = rect.minX + point.x
            let y = rect.minY + point.y
            path.move(to: CGPoint(x: x - 26, y: y + 34))
            path.addLine(to: CGPoint(x: x, y: y + 2))
            path.addLine(to: CGPoint(x: x + 26, y: y + 34))
            path.addLine(to: CGPoint(x: x + 12, y: y + 26))
            path.addLine(to: CGPoint(x: x, y: y + 38))
            path.addLine(to: CGPoint(x: x - 10, y: y + 26))
            path.closeSubpath()
        }
        return path.yearReviewRough(frequency: 0.06, amplitude: 1.5, seed: 4, step: 6)
    }
}

/// A flag planted on a point: the pole, or only the pennant for filling.
struct YearReviewFlagShape: Shape {
    var foot: CGPoint
    var pennantOnly = false

    func path(in rect: CGRect) -> Path {
        let x = rect.minX + foot.x
        let y = rect.minY + foot.y
        var path = Path()
        if pennantOnly {
            path.move(to: CGPoint(x: x, y: y - 82))
            path.addLine(to: CGPoint(x: x + 60, y: y - 68))
            path.addLine(to: CGPoint(x: x, y: y - 52))
            path.closeSubpath()
        } else {
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x, y: y - 82))
        }
        return path
    }
}

// MARK: - Clock and weekdays

/// A clock face with the busiest hour painted in.
struct YearReviewClockCard: View {
    var model: YearReviewRhythmModel

    private static let center = CGPoint(x: 235, y: 210)
    private static let radius: CGFloat = 150

    private static func angle(_ hour: Int) -> CGFloat {
        CGFloat(hour % 12) / 12 * 2 * CGFloat.pi - CGFloat.pi / 2
    }

    private static func point(_ angle: CGFloat, _ distance: CGFloat) -> CGPoint {
        CGPoint(x: center.x + distance * cos(angle), y: center.y + distance * sin(angle))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            YearReviewCard(edge: .rough, seed: 5)
                .frame(width: 470, height: 440)
            RoughRectangle(cornerRadius: Self.radius, seed: 11)
                .fill(Color(yearReviewHex: YearReviewPalette.notebook))
                .frame(width: Self.radius * 2, height: Self.radius * 2)
                .at(Self.center.x - Self.radius, Self.center.y - Self.radius)
            YearReviewWash(shape: YearReviewClockWedge(center: Self.center, radius: Self.radius - 6, hour: model.busiestHour),
                           hex: YearReviewPalette.amber, fine: true, edge: 2)
                .frame(width: 470, height: 440)
            RoughRectangle(cornerRadius: Self.radius, seed: 11)
                .stroke(YearReviewPalette.inkColor, lineWidth: 5)
                .frame(width: Self.radius * 2, height: Self.radius * 2)
                .at(Self.center.x - Self.radius, Self.center.y - Self.radius)
            numerals
            YearReviewClockHands(center: Self.center, hour: model.busiestHour, minuteHand: false)
                .stroke(YearReviewPalette.inkColor, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .frame(width: 470, height: 440)
            YearReviewClockHands(center: Self.center, hour: model.busiestHour, minuteHand: true)
                .stroke(YearReviewPalette.inkColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .frame(width: 470, height: 440)
            Circle()
                .fill(YearReviewPalette.inkColor)
                .frame(width: 18, height: 18)
                .at(Self.center.x - 9, Self.center.y - 9)
            YearReviewLine.hand(model.clockCaption, 42, width: 430, alignment: .center)
                .at(20, 376)
        }
        .frame(width: 470, height: 440, alignment: .topLeading)
    }

    private var numerals: some View {
        ForEach(1...12, id: \.self) { hour in
            let spot = Self.point(Self.angle(hour), Self.radius - 30)
            let isBusy = hour % 12 == model.busiestHour % 12 || hour % 12 == (model.busiestHour + 1) % 12
            YearReviewLine(text: String(hour), font: isBusy ? YearReviewFont.number(32) : YearReviewFont.caps(32),
                           color: YearReviewPalette.inkColor, lineHeight: 34, width: 44, alignment: .center)
                .at(spot.x - 22, spot.y - 17)
        }
    }
}

struct YearReviewClockWedge: Shape {
    var center: CGPoint
    var radius: CGFloat
    var hour: Int

    func path(in rect: CGRect) -> Path {
        let start = CGFloat(hour % 12) / 12 * 2 * CGFloat.pi - CGFloat.pi / 2
        let end = start + 2 * CGFloat.pi / 12
        let middle = CGPoint(x: rect.minX + center.x, y: rect.minY + center.y)
        var path = Path()
        path.move(to: middle)
        path.addArc(center: middle, radius: radius, startAngle: .radians(Double(start)), endAngle: .radians(Double(end)), clockwise: false)
        path.closeSubpath()
        return path
    }
}

struct YearReviewClockHands: Shape {
    var center: CGPoint
    var hour: Int
    var minuteHand: Bool

    func path(in rect: CGRect) -> Path {
        let angle = minuteHand ? -CGFloat.pi / 2 : CGFloat(hour % 12) / 12 * 2 * CGFloat.pi - CGFloat.pi / 2
        let length: CGFloat = minuteHand ? 112 : 80
        let middle = CGPoint(x: rect.minX + center.x, y: rect.minY + center.y)
        var path = Path()
        path.move(to: middle)
        path.addLine(to: CGPoint(x: middle.x + length * cos(angle), y: middle.y + length * sin(angle)))
        return path
    }
}

/// Seven bars for the days of the week, the busiest circled.
struct YearReviewWeekCard: View {
    var model: YearReviewRhythmModel

    private static let floor: CGFloat = 310
    /// Leaves room above the circled share for the card's label.
    private static let tallest: CGFloat = 165

    var body: some View {
        ZStack(alignment: .topLeading) {
            YearReviewCard(edge: .rough, seed: 8)
                .frame(width: 480, height: 420)
            // Below the tape that pins the card.
            YearReviewLine.caps(model.weekLabel, 26, color: YearReviewPalette.fadedInkColor, tracking: 2, width: 440, alignment: .center)
                .at(20, 56)
            ForEach(0..<7, id: \.self) { day in
                bar(day)
            }
            circled
            YearReviewLine.hand(model.weekCaption, 38, width: 450, alignment: .center)
                .at(15, 368)
        }
        .frame(width: 480, height: 420, alignment: .topLeading)
    }

    private func height(_ day: Int) -> CGFloat {
        guard day < model.weekdayHeights.count else { return 4 }
        return max(CGFloat(model.weekdayHeights[day]) * Self.tallest, 4)
    }

    private func bar(_ day: Int) -> some View {
        let x = 50 + CGFloat(day) * 60
        let barHeight = height(day)
        let isBusy = day == model.busiestWeekday
        return ZStack(alignment: .topLeading) {
            YearReviewWash(shape: RoundedRectangle(cornerRadius: 4),
                           hex: isBusy ? YearReviewPalette.red : YearReviewPalette.skyHighlighter, fine: true, edge: 2)
                .frame(width: 40, height: barHeight)
                .at(x, Self.floor - barHeight)
            YearReviewLine(text: day < model.weekdayInitials.count ? model.weekdayInitials[day] : "",
                           font: isBusy ? YearReviewFont.number(32) : YearReviewFont.caps(32),
                           color: YearReviewPalette.inkColor, lineHeight: 34, width: 50, alignment: .center)
                .at(x - 5, Self.floor + 14)
        }
    }

    private var circled: some View {
        let x = 50 + CGFloat(model.busiestWeekday) * 60 + 20
        let y = Self.floor - height(model.busiestWeekday) - 30
        return ZStack(alignment: .topLeading) {
            RoughRectangle(cornerRadius: 28, seed: 12)
                .stroke(Color(yearReviewHex: YearReviewPalette.penRed), lineWidth: 4)
                .frame(width: 88, height: 56)
                .at(x - 44, y - 28)
            YearReviewLine(text: model.busiestShare, font: YearReviewFont.number(30),
                           color: Color(yearReviewHex: YearReviewPalette.penRed), lineHeight: 32, width: 80, alignment: .center)
                .at(x - 40, y - 16)
        }
    }
}

// MARK: - Without hours and weekdays

/// The longest streak, when there is no clock to show.
struct YearReviewStreakCard: View {
    var model: YearReviewRhythmModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            YearReviewCard(edge: .rough, seed: 5)
                .frame(width: 470, height: 440)
            YearReviewIcon(name: .flame, size: 110, hex: YearReviewPalette.orangeRed, lineWidth: 4)
                .at(180, 30)
            YearReviewLine.number(model.streakNumber, 170, width: 410, alignment: .center)
                .at(30, 140)
            YearReviewLine.hand(model.streakWord, 52, width: 410, alignment: .center)
                .at(30, 290)
            YearReviewStreakTicks(days: min(model.streakDays, 60))
                .frame(width: 390, height: 40)
                .at(40, 346)
            YearReviewLine.hand(model.streakCaption, 34, color: YearReviewPalette.fadedInkColor, width: 410, alignment: .center)
                .at(30, 388)
        }
        .frame(width: 470, height: 440, alignment: .topLeading)
    }
}

/// The active days as a hand-drawn ring filled to their share of the year.
struct YearReviewActiveDaysCard: View {
    var model: YearReviewRhythmModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            YearReviewCard(edge: .rough, seed: 8)
                .frame(width: 480, height: 420)
            Circle()
                .stroke(YearReviewPalette.inkColor.opacity(0.12), lineWidth: 26)
                .frame(width: 250, height: 250)
                .at(115, 34)
            Circle()
                .trim(from: 0, to: CGFloat(model.activeShare))
                .stroke(Color(yearReviewHex: YearReviewPalette.amber), style: StrokeStyle(lineWidth: 26, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 250, height: 250)
                .at(115, 34)
            YearReviewLine.number(model.activeNumber, 110, width: 190, alignment: .center)
                .at(145, 96)
            YearReviewLine.hand(model.activeWord, 36, width: 190, alignment: .center)
                .at(145, 196)
            YearReviewLine.hand(model.activeShareText, 44, width: 440, alignment: .center)
                .at(20, 318)
        }
        .frame(width: 480, height: 420, alignment: .topLeading)
    }
}

/// One tick per day of the streak, the last one in red.
struct YearReviewStreakTicks: View {
    var days: Int

    /// More ticks than this would be hairlines; a longer streak is drawn as this many.
    static let maximumTicks = 240

    var body: some View {
        let count = min(max(days, 0), Self.maximumTicks)
        return ZStack(alignment: .topLeading) {
            YearReviewTicksShape(count: count, lastOnly: false)
                .fill(Color(yearReviewHex: YearReviewPalette.amber, opacity: 0.78))
            YearReviewTicksShape(count: count, lastOnly: true)
                .fill(Color(yearReviewHex: YearReviewPalette.orangeRed))
        }
    }
}

struct YearReviewTicksShape: Shape {
    var count: Int
    var lastOnly: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard count > 0 else { return path }
        // The mockup's 85 ticks were 11.35 apart; fewer keep that spacing, more squeeze in.
        let pitch = min(rect.width / CGFloat(count), 11.35)
        let width = max(pitch * 0.7, 1.2)
        for index in 0..<count {
            if lastOnly != (index == count - 1) { continue }
            let tall = rect.height * (0.57 + CGFloat((index * 37) % 17) / 17 * 0.24)
            let frame = CGRect(x: rect.minX + CGFloat(index) * pitch, y: rect.maxY - tall, width: width, height: tall)
            path.addRoundedRect(in: frame, cornerSize: CGSize(width: min(2, width / 2), height: min(2, width / 2)))
        }
        return path
    }
}

// MARK: - Closer

/// Next year's list on a scrap of ruled paper, built from this year's numbers.
struct YearReviewNextYearList: View {
    var model: YearReviewRhythmModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Color(yearReviewHex: YearReviewPalette.notebook))
                .shadow(color: YearReviewPalette.shadowColor(0.22), radius: 9, x: 0, y: 12)
            YearReviewRuledLines(spacing: 49, firstLine: 65)
                .fill(Color(yearReviewHex: YearReviewPalette.ruled))
                .frame(width: 420, height: 290)
                .clipped()
            VStack(alignment: .leading, spacing: 0) {
                YearReviewLine.marker(model.listTitle, 36, lineHeight: 48.0 / 36.0, width: 360)
                ForEach(model.list) { item in
                    HStack(spacing: 12) {
                        YearReviewCheckbox(isDone: item.isDone)
                        YearReviewLine.hand(item.text, 38, lineHeight: 49.0 / 38.0, width: 320)
                    }
                    .frame(height: 49)
                }
            }
            .at(26, 18)
        }
        .frame(width: 420, height: 290, alignment: .topLeading)
    }
}

struct YearReviewCheckbox: View {
    var isDone: Bool

    var body: some View {
        ZStack {
            if isDone {
                YearReviewSVGShape(data: "M4 16 L12 24 L28 4", viewBox: CGSize(width: 30, height: 30), roughness: 0.8)
                    .stroke(Color(yearReviewHex: YearReviewPalette.goodGreen),
                            style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            } else {
                RoughRectangle(seed: 14, amplitude: 1)
                    .stroke(YearReviewPalette.inkColor, lineWidth: 3)
                    .padding(3)
            }
        }
        .frame(width: 30, height: 30)
    }
}
