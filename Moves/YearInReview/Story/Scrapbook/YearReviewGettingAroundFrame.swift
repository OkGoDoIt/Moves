import SwiftUI

/// Chapter 5: on foot. How far, month by month as painted bars, and the steps behind it on
/// three notes.
struct YearReviewOnFootFrame: View {
    var context: YearReviewStoryContext

    private static let green = YearReviewPalette.green

    var body: some View {
        let model = YearReviewFootModel(stats: context.stats, units: context.units)
        return YearReviewScrapbookPage {
            YearReviewChapterHeader(
                number: 5, tint: .mint,
                line1: YearReviewCopyKey.footTitleLine1.text(), line2: YearReviewCopyKey.footTitleLine2.text(),
                titleSize: 116, brush: (x: 40, y: 296, width: 470, height: 70, seed: 21))
            YearReviewIcon(name: .walk, size: 190, hex: Self.green, lineWidth: 3.4)
                .at(820, 150, rotate: 6)
            total(model)
            months(model)
                .at(40, 700, rotate: -1)
            YearReviewTape(tint: .yellow, width: 170)
                .at(450, 676, rotate: 3)
            notes(model)
            lines(model)
        }
    }

    private func total(_ model: YearReviewFootModel) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewNumberWithUnit(number: model.totalNumber, unit: context.units.short, size: 190, unitSize: 76)
                .at(60, 410, rotate: -2)
            YearReviewLine.hand(model.totalCaption, 48, width: 700)
                .at(70, 590, rotate: -2)
        }
    }

    // MARK: Months

    private static let floor: CGFloat = 420
    private static let tallest: CGFloat = 270

    private func months(_ model: YearReviewFootModel) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewCard(edge: .torn, seed: 31)
                .frame(width: 1000, height: 520)
            YearReviewLine.caps(model.monthsLabel, 26, color: YearReviewPalette.fadedInkColor, tracking: 2, width: 420)
                .at(44, 34)
            if model.hasMonths {
                ForEach(0..<12, id: \.self) { month in
                    bar(model, month: month)
                }
                peak(model)
            } else {
                YearReviewLine.hand(model.monthsEmpty, 44, color: YearReviewPalette.fadedInkColor, width: 700, alignment: .center)
                    .at(150, 220)
            }
        }
        .frame(width: 1000, height: 520, alignment: .topLeading)
    }

    private static func barX(_ month: Int) -> CGFloat { 62 + CGFloat(month) * 76 }

    private func bar(_ model: YearReviewFootModel, month: Int) -> some View {
        let height = max(CGFloat(model.monthHeights[month]) * Self.tallest, 6)
        let isPeak = month == model.peakMonth
        return ZStack(alignment: .topLeading) {
            YearReviewWash(shape: RoundedRectangle(cornerRadius: 7), hex: isPeak ? YearReviewPalette.red : Self.green,
                           fine: true, edge: 2)
                .frame(width: 52, height: height)
                .at(Self.barX(month), Self.floor - height)
            YearReviewLine(text: model.monthInitials[month],
                           font: isPeak ? YearReviewFont.number(34) : YearReviewFont.caps(34),
                           color: isPeak ? Color(yearReviewHex: YearReviewPalette.penRed) : YearReviewPalette.softInkColor,
                           lineHeight: 38, width: 52, alignment: .center)
                .at(Self.barX(month), Self.floor + 18)
        }
    }

    @ViewBuilder
    private func peak(_ model: YearReviewFootModel) -> some View {
        if let month = model.peakMonth {
            let top = Self.floor - max(CGFloat(model.monthHeights[month]) * Self.tallest, 6)
            let x = Self.barX(month)
            // Words above the tallest bar, toward the side with room.
            if x > 500 {
                YearReviewLine.hand(model.peakLabel, 40, width: 440, alignment: .trailing)
                    .at(x + 52 - 440, max(top - 60, 70))
            } else {
                YearReviewLine.hand(model.peakLabel, 40, width: 440, alignment: .leading)
                    .at(x, max(top - 60, 70))
            }
        }
    }

    // MARK: Notes

    @ViewBuilder
    private func notes(_ model: YearReviewFootModel) -> some View {
        if let steps = model.steps {
            note(number: steps, caption: model.stepsCaption, hex: YearReviewPalette.sticky, icon: .steps)
                .at(50, 1270, rotate: -4)
        }
        if let average = model.averageSteps {
            note(number: average, caption: model.averageCaption, hex: YearReviewPalette.card, icon: .walk)
                .at(380, 1290, rotate: 2)
            YearReviewTape(tint: .blue, width: 120)
                .at(470, 1272, rotate: -6)
        }
        if let best = model.bestDaySteps, let caption = model.bestDayCaption {
            note(number: best, caption: caption, hex: 0xF6C9C4, icon: .star)
                .at(710, 1262, rotate: -2)
            YearReviewTape(tint: .kraft, width: 120)
                .at(800, 1244, rotate: 5)
        }
    }

    private func note(number: String, caption: String, hex: UInt32, icon: YearReviewIconName) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewStickyShape()
                .fill(Color(yearReviewHex: hex))
                .shadow(color: YearReviewPalette.shadowColor(0.22), radius: 9, x: 0, y: 12)
            YearReviewIcon(name: icon, size: 52)
                .at(26, 24)
            YearReviewLine.number(number, 80, width: 270)
                .at(26, 92)
            Text(caption)
                .font(YearReviewFont.hand(36))
                .foregroundStyle(YearReviewPalette.inkColor)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .frame(width: 270, alignment: .topLeading)
                .at(26, 172)
        }
        .frame(width: 320, height: 260, alignment: .topLeading)
    }

    // MARK: Lines

    private func lines(_ model: YearReviewFootModel) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if let walking = model.walkingLine {
                HStack(spacing: 16) {
                    YearReviewIcon(name: .walk, size: 58, hex: Self.green)
                    YearReviewLine.hand(walking, 48, width: 820)
                }
            }
            if let running = model.runningLine {
                HStack(spacing: 16) {
                    YearReviewIcon(name: .run, size: 58, hex: YearReviewPalette.orangeRed)
                    YearReviewLine.hand(running, 48, width: 820)
                }
            }
        }
        .at(60, 1610, rotate: -1)
    }
}

/// Chapter 4: how the distance was covered. A boarding pass for the flights, a notebook
/// page of bars for the ground, a sticky note, and a medal.
struct YearReviewGettingAroundFrame: View {
    var context: YearReviewStoryContext

    var body: some View {
        let model = YearReviewTransportModel(stats: context.stats, units: context.units)
        return YearReviewScrapbookPage {
            YearReviewChapterHeader(
                number: 4, tint: .blue,
                line1: YearReviewCopyKey.transportTitleLine1.text(), line2: YearReviewCopyKey.transportTitleLine2.text(),
                titleSize: 104, titleTop: 156, brush: (x: 34, y: 272, width: 400, height: 64, seed: 9))
            loop
            YearReviewTicket(model: model)
                .at(44, 390, rotate: -2)
            YearReviewTape(tint: .kraft, width: 130)
                .at(900, 368, rotate: 18)
            if let note = model.airShareNote {
                YearReviewLine.hand(note, 40, color: Color(yearReviewHex: YearReviewPalette.ticketBlue), width: 620, alignment: .trailing)
                    .at(410, 780, rotate: -3)
            }
            YearReviewNotebook(model: model, unit: context.units.short)
                .at(40, 830, rotate: 1)
            YearReviewTape(tint: .pink, width: 150)
                .at(60, 812, rotate: -30)
            YearReviewTape(tint: .pink, width: 150)
                .at(900, 1500, rotate: -28)
            YearReviewStickyNote(model: model)
                .at(66, 1580, rotate: -4)
            YearReviewMedal(model: model)
                .at(510, 1560)
        }
    }

    private var loop: some View {
        ZStack(alignment: .topLeading) {
            YearReviewDoodle(kind: .loopingPlane, width: 300)
            YearReviewSilhouette.Airliner(degrees: -24)
                .fill(YearReviewPalette.inkColor)
                .frame(width: 44, height: 44)
                .at(266, 0)
        }
        .frame(width: 310, height: 200, alignment: .topLeading)
        .at(720, 150)
    }
}

/// The boarding pass, or with no flights a "ground pass" on the same card.
struct YearReviewTicket: View {
    var model: YearReviewTransportModel

    private static let blue = Color(yearReviewHex: YearReviewPalette.ticketBlue)

    var body: some View {
        ZStack(alignment: .topLeading) {
            main
            YearReviewDashedRule()
                .stroke(Color(yearReviewHex: 0xB5A88F), style: StrokeStyle(lineWidth: 3, dash: [10, 9]))
                .frame(width: 4, height: 360)
                .at(700, 10)
            stub
                .at(704, 0)
        }
        .frame(width: 992, height: 380, alignment: .topLeading)
    }

    private var main: some View {
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 0, topTrailingRadius: 0)
                .fill(YearReviewPalette.cardColor)
                .shadow(color: YearReviewPalette.shadowColor(0.25), radius: 9, x: 0, y: 14)
            Self.blue
                .frame(width: 700, height: 78)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 0))
            YearReviewLine.caps(model.passHeader, 40, color: YearReviewPalette.cardColor, tracking: 4, width: 560)
                .at(34, 17)
            YearReviewIcon(name: model.isBoardingPass ? .plane : .route, size: 46, hex: YearReviewPalette.card)
                .at(620, 16)
            YearReviewLine.caps(model.passLabel, 22, color: YearReviewPalette.fadedInkColor, tracking: 2, width: 400)
                .at(34, 100)
            YearReviewNumberWithUnit(number: model.passNumber, unit: "", size: 170, unitSize: 80, width: 640)
                .at(30, 130)
            HStack(alignment: .top, spacing: 44) {
                ForEach(model.passStats) { stat in
                    VStack(alignment: .leading, spacing: 0) {
                        YearReviewLine.caps(stat.label, 22, color: YearReviewPalette.fadedInkColor, tracking: 2)
                        YearReviewLine.number(stat.value, 54, color: Color(yearReviewHex: stat.hex))
                    }
                }
            }
            .at(34, 290)
            if let confirmed = model.isConfirmed {
                YearReviewRubberStamp(text: model.stampText, hex: confirmed ? YearReviewPalette.goodGreen : YearReviewPalette.penRed)
                    .at(500, 272, rotate: -9)
            }
        }
        .frame(width: 700, height: 380, alignment: .topLeading)
    }

    private var stub: some View {
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 18, topTrailingRadius: 18)
                .fill(YearReviewPalette.cardColor)
                .shadow(color: YearReviewPalette.shadowColor(0.25), radius: 9, x: 0, y: 14)
            Self.blue
                .frame(width: 288, height: 78)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 18))
            YearReviewLine.caps(model.seat, 32, color: YearReviewPalette.cardColor, tracking: 3, width: 240)
                .at(26, 21)
            stubTitle
                .frame(width: 240, height: 62, alignment: .leading)
                .at(26, 104)
            YearReviewLine.caps(model.stubLabel, 22, color: YearReviewPalette.fadedInkColor, tracking: 2, width: 240)
                .at(26, 178)
            YearReviewBarcode()
                .fill(YearReviewPalette.inkColor)
                .frame(width: 236, height: 110)
                .at(26, 226)
        }
        .frame(width: 288, height: 380, alignment: .topLeading)
    }

    @ViewBuilder private var stubTitle: some View {
        if model.stubIsRoute {
            HStack(spacing: 12) {
                Text(model.stubFrom)
                    .font(YearReviewFont.number(62))
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 26, weight: .bold))
                Text(model.stubTo)
                    .font(YearReviewFont.number(62))
            }
            .foregroundStyle(YearReviewPalette.inkColor)
            .lineLimit(1)
            .minimumScaleFactor(0.3)
        } else {
            Text(model.stubTitle)
                .font(YearReviewFont.number(58))
                .foregroundStyle(YearReviewPalette.inkColor)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
        }
    }
}

/// "CONFIRMED" or "ESTIMATED", inked on at an angle.
struct YearReviewRubberStamp: View {
    var text: String
    var hex: UInt32

    var body: some View {
        YearReviewLine(text: text.uppercased(), font: YearReviewFont.number(30), color: Color(yearReviewHex: hex),
                       lineHeight: 34, width: 150, alignment: .center, tracking: 2)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .overlay {
                RoughRectangle(cornerRadius: 8, seed: 6)
                    .stroke(Color(yearReviewHex: hex), lineWidth: 4)
            }
            .opacity(0.82)
    }
}

struct YearReviewBarcode: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for bar in YearReviewTransportModel.barcode(width: rect.width) {
            path.addRect(CGRect(x: rect.minX + bar.minX, y: rect.minY, width: bar.width, height: rect.height))
        }
        return path
    }
}

/// The notebook page: ground distance, then one brush-stroke bar per way of travel.
struct YearReviewNotebook: View {
    var model: YearReviewTransportModel
    var unit: String

    private static let width: CGFloat = 1000
    private static let height: CGFloat = 700
    private static let barStart: CGFloat = 330
    private static let barRoom: CGFloat = 470

    /// Rows are 100 apart as in the mockup until there are more than five.
    private var pitch: CGFloat {
        let count = CGFloat(max(model.rows.count, 1))
        return min(100, (model.footnote == nil ? 560 : 504) / count)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Color(yearReviewHex: YearReviewPalette.notebook))
                .shadow(color: YearReviewPalette.shadowColor(0.22), radius: 13, x: 0, y: 14)
            YearReviewRuledLines(spacing: 63, firstLine: 181)
                .fill(Color(yearReviewHex: YearReviewPalette.ruled))
                .frame(width: Self.width, height: Self.height)
                .clipped()
            Rectangle()
                .fill(Color(yearReviewHex: YearReviewPalette.margin))
                .frame(width: 3, height: Self.height)
                .at(120, 0)
            header
            ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                rowView(row, top: 126 + CGFloat(index) * pitch)
            }
            if let footnote = model.footnote {
                YearReviewLine.hand(footnote, 34, color: YearReviewPalette.fadedInkColor, width: 820)
                    .at(150, 640)
            }
        }
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
    }

    private var header: some View {
        ZStack(alignment: .topLeading) {
            YearReviewLine.hand(model.groundTitle, 58, width: 350)
                .at(150, 28)
            YearReviewNumberWithUnit(number: model.groundNumber, unit: unit, size: 86, unitSize: 44, width: 270)
                .at(516, 22)
            if let delta = model.groundDelta {
                YearReviewSVGShape(
                    data: "M30 14 C 90 -4, 186 12, 180 50 C 174 90, 50 96, 16 70 C -6 52, 20 22, 66 14",
                    viewBox: CGSize(width: 190, height: 96))
                    .stroke(Color(yearReviewHex: YearReviewPalette.penRed), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .frame(width: 190, height: 96)
                    .at(790, 16)
                YearReviewLine.hand(delta, 50, color: Color(yearReviewHex: YearReviewPalette.penRed), width: 150, alignment: .center)
                    .at(810, 38)
            }
        }
    }

    private func rowView(_ row: YearReviewTransportModel.Row, top: CGFloat) -> some View {
        let scale = min(pitch / 100, 1)
        let barWidth = max(44, CGFloat(row.share) * Self.barRoom)
        let barHeight = 70 * scale
        return ZStack(alignment: .topLeading) {
            YearReviewModeIcon(modeID: row.modeID, symbol: row.symbol, size: 64 * scale, hex: row.hex)
                .at(28 + 32 * (1 - scale), top + 4)
            VStack(alignment: .leading, spacing: -4) {
                YearReviewLine.hand(row.name, 46 * scale, lineHeight: 1.0, width: 176)
                YearReviewLine.hand(row.time, 30 * scale, color: YearReviewPalette.fadedInkColor, lineHeight: 1.0, width: 176)
            }
            .at(150, top - 8)
            bar(row, width: barWidth, height: barHeight)
                .at(Self.barStart, top + 2)
            YearReviewNumberWithUnit(number: row.value, unit: unit, size: 56 * scale, unitSize: 30 * scale)
                .at(Self.barStart + barWidth + 22, top + 10)
        }
    }

    @ViewBuilder
    private func bar(_ row: YearReviewTransportModel.Row, width: CGFloat, height: CGFloat) -> some View {
        let stroke = BrushStroke(seed: abs(row.id.hashValueStable) % 40 + 2)
        if row.kind == .unidentified {
            // Not a color: nobody knows what these trips were, and the bar says so.
            YearReviewHatch(spacing: 11)
                .stroke(Color(yearReviewHex: row.hex), lineWidth: 3.5)
                .frame(width: width, height: height)
                .clipShape(stroke)
                .overlay {
                    stroke.stroke(Color(yearReviewHex: row.hex), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                }
        } else {
            stroke
                .fill(Color(yearReviewHex: row.hex, opacity: 0.85))
                .frame(width: width, height: height)
        }
    }
}

extension String {
    /// A hash that is the same on every launch (`hashValue` is not), for seeding shapes.
    var hashValueStable: Int {
        Int(truncatingIfNeeded: YearReviewRandom.seed(for: self) & 0x7FFF_FFFF)
    }
}

/// The yellow sticky note: steps, or with no step count the time spent moving.
struct YearReviewStickyNote: View {
    var model: YearReviewTransportModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            YearReviewStickyShape()
                .fill(Color(yearReviewHex: YearReviewPalette.sticky))
                .shadow(color: YearReviewPalette.shadowColor(0.25), radius: 9, x: 0, y: 12)
            YearReviewIcon(name: model.stickyIsSteps ? .steps : .clock, size: 62)
                .at(30, 30)
            if let since = model.stickySince {
                YearReviewLine.hand(since, 34, color: Color(yearReviewHex: 0x7A5B10), width: 280)
                    .at(110, 42)
            }
            YearReviewLine.number(model.stickyNumber, 104, width: 370)
                .at(30, 100)
            YearReviewLine.hand(model.stickyLabel, 44, width: 370)
                .at(30, 198)
        }
        .frame(width: 430, height: 290, alignment: .topLeading)
    }
}

/// A square note with one corner folded away.
struct YearReviewStickyShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.88))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.92, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The medal: marathons run, or when there is no marathon in the year the biggest month.
struct YearReviewMedal: View {
    var model: YearReviewTransportModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            YearReviewSVGShape(data: "M70 0 L120 120 L160 120 L110 0Z", viewBox: CGSize(width: 460, height: 330))
                .fill(Color(yearReviewHex: YearReviewPalette.ticketBlue))
                .frame(width: 460, height: 330)
            YearReviewSVGShape(data: "M190 0 L140 120 L180 120 L230 0Z", viewBox: CGSize(width: 460, height: 330))
                .fill(Color(yearReviewHex: YearReviewPalette.red))
                .frame(width: 460, height: 330)
            RoughRectangle(cornerRadius: 104, seed: 3)
                .fill(Color(yearReviewHex: YearReviewPalette.sunshine))
                .overlay {
                    RoughRectangle(cornerRadius: 104, seed: 3)
                        .stroke(Color(yearReviewHex: 0xA9780E), lineWidth: 7)
                }
                .frame(width: 208, height: 208)
                .at(46, 96)
            Circle()
                .stroke(Color(yearReviewHex: 0xA9780E), style: StrokeStyle(lineWidth: 3, dash: [5, 7]))
                .frame(width: 160, height: 160)
                .at(70, 120)
            YearReviewLine(text: model.medalNumber, font: YearReviewFont.number(model.flourish == .marathons ? 92 : 76),
                           color: Color(yearReviewHex: 0x5A3D05), lineHeight: 84, width: 148, alignment: .center)
                .at(76, 140)
            YearReviewLine.caps(model.medalCaption, 24, color: Color(yearReviewHex: 0x5A3D05), tracking: 2, width: 140, alignment: .center)
                .at(80, 226)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(model.medalLines.enumerated()), id: \.offset) { index, line in
                    YearReviewLine.hand(line, 40, width: 250)
                        .padding(.leading, CGFloat(index) * 6)
                }
            }
            .at(262, 100, rotate: -6)
        }
        .frame(width: 520, height: 330, alignment: .topLeading)
    }
}
