import SwiftUI

// The neon look's chapters: the same content as the scrapbook's countries, cities,
// getting around, and rhythm frames, from the same models, drawn as light on a dark grid.
// Only the look differs, so the two stories always say the same things.

// MARK: - Shared pieces

enum YearReviewNeon {
    static let night = Color(yearReviewHex: YearReviewPalette.neonNight)
    static let label = Color(yearReviewHex: YearReviewPalette.neonLabel)
    static let text = Color(yearReviewHex: YearReviewPalette.neonText)
    static let dimLine = Color(yearReviewHex: 0x2B3A6B)

    /// The color a country is lit in, the same on every neon frame and the cover's legend.
    static func countryHex(_ code: String?, in stats: YearReviewStats) -> UInt32 {
        guard let code, let index = stats.countries.firstIndex(where: { $0.id == code }) else {
            return YearReviewPalette.neonViolet
        }
        return YearReviewNeonMap.countryHex(at: index)
    }

    /// A way of travel as light: the timeline's own hue, brightened for the dark.
    static func modeHex(_ modeID: String, fallback: UInt32) -> UInt32 {
        switch modeID {
        case "walking": return YearReviewPalette.neonGreen
        case "running": return 0xFF9E5C
        case "automotive": return YearReviewPalette.neonViolet
        case "train": return YearReviewPalette.neonCyan
        case "cycling": return 0x5CFFC8
        case "motorbike", "bus": return YearReviewPalette.neonPink
        case "boat", "swimming": return 0x5CA8FF
        default: return YearReviewPalette.mix(fallback, with: 0xFFFFFF, amount: 0.45)
        }
    }
}

/// The night sky every neon frame is drawn on.
struct YearReviewNeonBackground: View {
    var body: some View {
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
}

/// A neon frame: the sky, then the frame's pieces placed from the top-left corner.
struct YearReviewNeonPage<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            YearReviewNeonBackground()
            content()
        }
        .frame(width: YearReviewCanvasSize.width, height: YearReviewCanvasSize.height, alignment: .topLeading)
    }
}

/// "CHAPTER 02" in small caps over a two-line title, cyan then pink.
struct YearReviewNeonHeader: View {
    var number: Int
    var line1: String
    var line2: String
    var size: CGFloat = 118

    var body: some View {
        ZStack(alignment: .topLeading) {
            YearReviewLine(text: YearReviewCopyKey.chapter.text(["number": String(format: "%02d", number)]).uppercased(),
                           font: YearReviewFont.neon(26), color: YearReviewNeon.label, lineHeight: 34, width: 940, tracking: 6)
                .at(70, 90)
            VStack(alignment: .leading, spacing: 0) {
                YearReviewNeonGlowLine(text: line1, hex: YearReviewPalette.neonCyan, size: size)
                YearReviewNeonGlowLine(text: line2, hex: YearReviewPalette.neonPink, size: size)
            }
            .at(66, 136)
        }
    }
}

/// One line of glowing capitals, fitted to the frame's width.
struct YearReviewNeonGlowLine: View {
    var text: String
    var hex: UInt32
    var size: CGFloat
    var width: CGFloat = 960

    var body: some View {
        YearReviewLine(text: text.uppercased(), font: YearReviewFont.neonBold(size), color: Color(yearReviewHex: hex),
                       lineHeight: size * 0.92, width: width, tracking: -size / 30)
            .yearReviewGlow(hex, strength: 1)
    }
}

/// A glass panel outlined in light.
struct YearReviewNeonPanel: View {
    var hex: UInt32
    var cornerRadius: CGFloat = 28
    var glow: Double = 0.7

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(Color(yearReviewHex: hex, opacity: 0.07))
            shape.fill(Color(yearReviewHex: 0x0A0B24, opacity: 0.55))
            shape.stroke(Color(yearReviewHex: hex), lineWidth: 2.2)
                .yearReviewGlow(hex, strength: glow * 0.6)
        }
    }
}

/// A big glowing number with its word beside it on one baseline.
struct YearReviewNeonFigure: View {
    var number: String
    var word: String
    var hex: UInt32
    var size: CGFloat
    var wordSize: CGFloat
    var width: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.12) {
            Text(number)
                .font(YearReviewFont.neonBold(size))
                .tracking(-size / 28)
                .foregroundStyle(Color(yearReviewHex: hex))
                .yearReviewGlow(hex, strength: 0.9)
            Text(word.uppercased())
                .font(YearReviewFont.neon(wordSize))
                .tracking(3)
                .foregroundStyle(YearReviewNeon.text)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: width, alignment: .leading)
    }
}

// MARK: - Countries

/// Chapter 2 in light: the two countries with the most days face off, then the year as
/// one bar, then the rest of the countries as lit outlines.
struct YearReviewNeonCountriesFrame: View {
    var context: YearReviewStoryContext

    private var stats: YearReviewStats { context.stats }

    var body: some View {
        let model = YearReviewCountriesModel(stats: stats)
        return YearReviewNeonPage {
            YearReviewNeonHeader(number: 2, line1: YearReviewCopyKey.countriesTitleLine1.text(),
                                 line2: YearReviewCopyKey.countriesTitleLine2.text())
            YearReviewLine(text: "\(model.noteLine1) \(model.noteLine2)", font: YearReviewFont.neon(32),
                           color: YearReviewNeon.text, lineHeight: 42, width: 940)
                .at(70, 384)
            cards(model)
            YearReviewLine(text: model.takeaway, font: YearReviewFont.neonBold(36),
                           color: Color(yearReviewHex: YearReviewPalette.neonYellow), lineHeight: 46, width: 940, alignment: .center)
                .yearReviewGlow(YearReviewPalette.neonYellow, strength: 0.35)
                .at(70, 1088)
            yearBar(model)
            others(model)
        }
    }

    // MARK: Cards

    @ViewBuilder
    private func cards(_ model: YearReviewCountriesModel) -> some View {
        switch model.layout {
        case .empty:
            YearReviewLine(text: model.takeaway, font: YearReviewFont.neon(40), color: YearReviewNeon.text,
                           lineHeight: 50, width: 940, alignment: .center)
                .at(70, 700)
        case .single:
            if let only = model.cards.first {
                panel(only, width: 960).at(60, 470)
            }
        case .versus:
            if model.cards.count >= 2 {
                panel(model.cards[0], width: 470).at(50, 470)
                panel(model.cards[1], width: 470).at(560, 470)
                versus.at(495, 700)
            }
        }
    }

    private func panel(_ card: YearReviewCountriesModel.Card, width: CGFloat) -> some View {
        let hex = YearReviewNeonMap.countryHex(at: card.index)
        return ZStack(alignment: .topLeading) {
            YearReviewNeonPanel(hex: hex)
                .frame(width: width, height: 570)
            if YearReviewCountrySilhouette.has(card.country.id, world: context.world) {
                YearReviewCountrySilhouette(world: context.world, code: card.country.id)
                    .stroke(Color(yearReviewHex: hex, opacity: 0.3), lineWidth: 1.5)
                    .frame(width: 220, height: 220)
                    .at(width - 250, 300)
            }
            HStack(spacing: 14) {
                Text(PlacesGeography.flagEmoji(forCountryCode: card.country.id))
                    .font(.system(size: 52))
                    .fixedSize()
                YearReviewLine(text: YearReviewFormat.countryTitle(card.country).uppercased(), font: YearReviewFont.neonBold(40),
                               color: Color(yearReviewHex: hex), lineHeight: 50, width: width - 130, tracking: 2)
            }
            .at(34, 36)
            YearReviewNeonFigure(number: card.days, word: card.daysWord, hex: hex, size: 168, wordSize: 34, width: width - 60)
                .at(32, 110)
            Rectangle()
                .fill(Color(yearReviewHex: hex, opacity: 0.35))
                .frame(width: width - 68, height: 1.5)
                .at(34, 312)
            VStack(alignment: .leading, spacing: 10) {
                fact(card.cities, card.citiesWord, highlighted: card.highlightsCities, hex: hex)
                fact(card.share, YearReviewCopyKey.countriesShareOfYear.text(), highlighted: card.highlightsShare, hex: hex)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(card.cityLines.prefix(2).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(YearReviewFont.neon(25))
                            .foregroundStyle(YearReviewNeon.label)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                .padding(.top, 8)
            }
            .frame(width: width - 68, alignment: .leading)
            .at(34, 334)
        }
        .frame(width: width, height: 570, alignment: .topLeading)
    }

    private func fact(_ value: String, _ word: String, highlighted: Bool, hex: UInt32) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(value)
                .font(YearReviewFont.neonBold(44))
                .foregroundStyle(highlighted ? Color(yearReviewHex: hex) : Color.white)
                .yearReviewGlow(hex, strength: highlighted ? 0.6 : 0)
            if !word.isEmpty {
                Text(word)
                    .font(YearReviewFont.neon(30))
                    .foregroundStyle(YearReviewNeon.text)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private var versus: some View {
        ZStack {
            Circle().fill(YearReviewNeon.night)
            Circle().stroke(Color.white, lineWidth: 2.5)
                .yearReviewGlow(0xFFFFFF, strength: 0.4)
            Text(YearReviewCopyKey.countriesVs.text().uppercased())
                .font(YearReviewFont.neonBold(30))
                .foregroundStyle(Color.white)
        }
        .frame(width: 90, height: 90)
    }

    // MARK: The year as a bar

    private func yearBar(_ model: YearReviewCountriesModel) -> some View {
        let width: CGFloat = 940
        let height: CGFloat = 60
        var x: CGFloat = 0
        var pieces: [(segment: YearReviewCountriesModel.Segment, x: CGFloat, width: CGFloat)] = []
        for segment in model.segments {
            let pieceWidth = width * CGFloat(segment.share)
            pieces.append((segment, x, pieceWidth))
            x += pieceWidth
        }
        return ZStack(alignment: .topLeading) {
            YearReviewLine(text: model.barTitle.uppercased(), font: YearReviewFont.neon(24), color: YearReviewNeon.label,
                           lineHeight: 30, width: width, tracking: 4)
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color.white.opacity(0.05)).frame(width: width, height: height)
                ForEach(pieces, id: \.segment.id) { piece in
                    segment(piece.segment, width: piece.width, height: height)
                        .at(piece.x, 0)
                }
                Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1.5).frame(width: width, height: height)
            }
            .frame(width: width, height: height)
            .clipShape(Capsule())
            .at(0, 44)
            if let caption = model.barCaption {
                YearReviewLine(text: caption, font: YearReviewFont.neon(24), color: YearReviewNeon.label,
                               lineHeight: 30, width: width)
                    .at(0, 118)
            }
        }
        .at(70, 1160)
    }

    @ViewBuilder
    private func segment(_ segment: YearReviewCountriesModel.Segment, width: CGFloat, height: CGFloat) -> some View {
        switch segment.kind {
        case .country(let index):
            let hex = YearReviewNeonMap.countryHex(at: index)
            ZStack {
                Rectangle().fill(Color(yearReviewHex: hex, opacity: 0.85))
                YearReviewLine(text: (width > 260 ? segment.label : segment.shortLabel).uppercased(),
                               font: YearReviewFont.neonBold(26), color: YearReviewNeon.night,
                               lineHeight: 32, width: max(width - 16, 1), alignment: .center, tracking: 1)
            }
            .frame(width: max(width - 3, 1), height: height)
        case .others:
            Rectangle().fill(Color(yearReviewHex: YearReviewPalette.neonYellow, opacity: 0.85))
                .frame(width: max(width - 3, 1), height: height)
        case .rest:
            YearReviewNeonHatch()
                .stroke(Color.white.opacity(0.22), lineWidth: 2)
                .frame(width: width, height: height)
                .clipped()
        }
    }

    // MARK: The rest of the countries

    @ViewBuilder
    private func others(_ model: YearReviewCountriesModel) -> some View {
        if !model.stamps.isEmpty {
            YearReviewLine(text: model.stampsTitle.uppercased(), font: YearReviewFont.neon(24), color: YearReviewNeon.label,
                           lineHeight: 30, width: 940, tracking: 4)
                .at(70, 1340)
            let stamps = Array(model.stamps.prefix(6))
            let pitch: CGFloat = 940 / 6
            ForEach(Array(stamps.enumerated()), id: \.element.id) { index, stamp in
                badge(stamp)
                    .at(70 + CGFloat(index) * pitch, 1390)
            }
            if let more = model.moreStamps {
                YearReviewLine(text: more, font: YearReviewFont.neon(26), color: YearReviewNeon.label,
                               lineHeight: 34, width: 940, alignment: .trailing)
                    .at(70, 1650)
            }
        }
    }

    private func badge(_ stamp: YearReviewCountriesModel.Stamp) -> some View {
        let hex = stamp.countryCode.map { YearReviewNeon.countryHex($0, in: stats) } ?? YearReviewPalette.neonYellow
        return ZStack(alignment: .top) {
            YearReviewNeonPanel(hex: hex, cornerRadius: 22, glow: 0.5)
                .frame(width: 140, height: 230)
            VStack(spacing: 6) {
                art(stamp, hex: hex)
                    .frame(width: 96, height: 96)
                    .padding(.top, 18)
                Text(stamp.days.uppercased())
                    .font(YearReviewFont.neonBold(28))
                    .foregroundStyle(Color(yearReviewHex: hex))
                    .yearReviewGlow(hex, strength: 0.4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(stamp.name.uppercased())
                    .font(YearReviewFont.neon(18))
                    .tracking(1.5)
                    .foregroundStyle(YearReviewNeon.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
            }
            .frame(width: 124)
        }
        .frame(width: 140, height: 230)
    }

    @ViewBuilder
    private func art(_ stamp: YearReviewCountriesModel.Stamp, hex: UInt32) -> some View {
        if let code = stamp.countryCode, YearReviewCountrySilhouette.has(code, world: context.world) {
            YearReviewCountrySilhouette(world: context.world, code: code)
                .stroke(Color(yearReviewHex: hex), lineWidth: 2)
                .yearReviewGlow(hex, strength: 0.5)
        } else if let code = stamp.countryCode {
            Text(PlacesGeography.flagEmoji(forCountryCode: code))
                .font(.system(size: 60))
                .fixedSize()
        } else {
            YearReviewIcon(name: .pin, size: 80, hex: hex, lineWidth: 4)
                .yearReviewGlow(hex, strength: 0.5)
        }
    }
}

/// Diagonal lines for the days with no long stay.
struct YearReviewNeonHatch: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        var offset = -rect.height
        while offset < rect.width {
            path.move(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + offset + rect.height, y: rect.minY))
            offset += 14
        }
        return path
    }
}

// MARK: - Cities

/// Chapter 3 in light: how many cities, a lit map of each region, then one point of
/// light per city.
struct YearReviewNeonCitiesFrame: View {
    var context: YearReviewStoryContext

    private var stats: YearReviewStats { context.stats }

    var body: some View {
        let model = YearReviewCitiesModel(stats: stats)
        return YearReviewNeonPage {
            YearReviewLine(text: YearReviewCopyKey.chapter.text(["number": "03"]).uppercased(),
                           font: YearReviewFont.neon(26), color: YearReviewNeon.label, lineHeight: 34, width: 940, tracking: 6)
                .at(70, 90)
            if model.isEmpty {
                YearReviewNeonGlowLine(text: model.emptyTitle, hex: YearReviewPalette.neonCyan, size: 100, width: 940)
                    .at(66, 150)
                YearReviewLine(text: model.emptyNote, font: YearReviewFont.neon(34), color: YearReviewNeon.text,
                               lineHeight: 44, width: 940)
                    .at(70, 300)
            } else {
                title(model)
                maps(model)
                // Each city carries its country's flag, so no legend.
                grids(model)
                YearReviewLine(text: model.footer, font: YearReviewFont.neon(32), color: YearReviewNeon.text,
                               lineHeight: 42, width: 940, alignment: .center)
                    .at(70, 1810)
            }
        }
    }

    private func title(_ model: YearReviewCitiesModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 26) {
            Text(model.total)
                .font(YearReviewFont.neonBold(230))
                .tracking(-8)
                .foregroundStyle(Color(yearReviewHex: YearReviewPalette.neonYellow))
                .yearReviewGlow(YearReviewPalette.neonYellow, strength: 1)
            VStack(alignment: .leading, spacing: 6) {
                Text(model.titleWord.uppercased())
                    .font(YearReviewFont.neonBold(96))
                    .tracking(-2)
                    .foregroundStyle(Color(yearReviewHex: YearReviewPalette.neonPink))
                    .yearReviewGlow(YearReviewPalette.neonPink, strength: 1)
                Text(model.subtitle)
                    .font(YearReviewFont.neon(28))
                    .foregroundStyle(YearReviewNeon.text)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
        }
        .frame(width: 960, height: 240, alignment: .leading)
        .at(60, 124)
    }

    @ViewBuilder
    private func maps(_ model: YearReviewCitiesModel) -> some View {
        if model.groups.count >= 2 {
            YearReviewNeonRegionMap(context: context, group: model.groups[0], size: CGSize(width: 475, height: 560))
                .at(50, 400)
            YearReviewNeonRegionMap(context: context, group: model.groups[1], size: CGSize(width: 475, height: 560))
                .at(555, 400)
        } else if let group = model.groups.first {
            YearReviewNeonRegionMap(context: context, group: group, size: CGSize(width: 980, height: 560))
                .at(50, 400)
        }
    }

    @ViewBuilder
    private func grids(_ model: YearReviewCitiesModel) -> some View {
        if model.groups.count >= 2 {
            grid(model.groups[0], width: 460).at(60, 1000)
            grid(model.groups[1], width: 460).at(565, 1000)
        } else if let group = model.groups.first {
            grid(group, width: 960).at(60, 1000)
        }
    }

    private func grid(_ group: YearReviewCitiesModel.Group, width: CGFloat) -> some View {
        let hex = YearReviewNeon.countryHex(group.gridCities.first?.countryCode, in: stats)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(group.count)
                    .font(YearReviewFont.neonBold(84))
                    .foregroundStyle(Color(yearReviewHex: hex))
                    .yearReviewGlow(hex, strength: 0.7)
                Text(group.heading)
                    .font(YearReviewFont.neon(32))
                    .foregroundStyle(YearReviewNeon.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .frame(width: width, height: 96, alignment: .leading)
            YearReviewNeonCityList(cities: group.gridCities, stats: stats, width: width, height: 660)
        }
    }

    private func legend(_ model: YearReviewCitiesModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(model.legendRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 26) {
                    ForEach(row) { item in
                        let hex = YearReviewNeon.countryHex(item.id, in: stats)
                        HStack(spacing: 10) {
                            Circle()
                                .fill(Color(yearReviewHex: hex))
                                .frame(width: 16, height: 16)
                                .yearReviewGlow(hex, strength: 0.6)
                            Text(item.text)
                                .font(YearReviewFont.neon(26))
                                .foregroundStyle(YearReviewNeon.text)
                                .lineLimit(1)
                        }
                        .fixedSize()
                    }
                }
            }
        }
        .frame(width: 960, alignment: .leading)
        .minimumScaleFactor(0.7)
        .at(60, 1690)
    }
}

/// One region in light: the land dim, the year's countries outlined, each city a point
/// sized by its days, and names where they fit.
struct YearReviewNeonRegionMap: View {
    var context: YearReviewStoryContext
    var group: YearReviewCitiesModel.Group
    var size: CGSize

    private static let titleBand: CGFloat = 70

    private var mapSize: CGSize { CGSize(width: size.width - 24, height: size.height - Self.titleBand - 12) }

    private var window: YearReviewMapWindow {
        YearReviewMapWindow.fitting(
            group.mapCities.map { ($0.latitude, $0.longitude) },
            aspect: Double(mapSize.width / mapSize.height),
            minimumSpan: 22,
            padding: 1.5,
            maximumSpan: 150 * Double(mapSize.width / mapSize.height)
        )
    }

    var body: some View {
        let window = self.window
        let stats = context.stats
        let marks = YearReviewCityInset.marks(for: group.mapCities, window: window, mapSize: mapSize, stats: stats)
        let hex = YearReviewNeon.countryHex(group.mapCities.first?.countryCode, in: stats)
        return ZStack(alignment: .topLeading) {
            YearReviewNeonPanel(hex: 0x4C6FD8, cornerRadius: 26, glow: 0.3)
                .frame(width: size.width, height: size.height)
            ZStack(alignment: .topLeading) {
                Color.clear
                if let world = context.world {
                    land(world, window)
                }
                ForEach(marks) { mark in
                    let markHex = YearReviewNeon.countryHex(group.mapCities.first { $0.id == mark.id }?.countryCode, in: stats)
                    let radius = max(mark.radius * 0.7, 4)
                    Circle()
                        .fill(Color(yearReviewHex: markHex, opacity: 0.22))
                        .frame(width: radius * 5, height: radius * 5)
                        .at(mark.center.x - radius * 2.5, mark.center.y - radius * 2.5)
                    Circle()
                        .fill(Color.white)
                        .frame(width: radius * 2, height: radius * 2)
                        .shadow(color: Color(yearReviewHex: markHex), radius: 6)
                        .at(mark.center.x - radius, mark.center.y - radius)
                }
                ForEach(marks.filter { $0.labelCenter != nil }) { mark in
                    if let center = mark.labelCenter {
                        Text(mark.label.uppercased())
                            .font(YearReviewFont.neonBold(17))
                            .tracking(1)
                            .foregroundStyle(Color(yearReviewHex: 0xDCE6FF))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .shadow(color: YearReviewNeon.night, radius: 2)
                            .shadow(color: YearReviewNeon.night, radius: 2)
                            .frame(width: mark.labelSize.width * 1.15, height: mark.labelSize.height)
                            .at(center.x - mark.labelSize.width * 0.575, center.y - mark.labelSize.height / 2)
                    }
                }
            }
            .frame(width: mapSize.width, height: mapSize.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .at(12, 12)
            YearReviewLine(text: group.mapTitle.uppercased(), font: YearReviewFont.neonBold(34),
                           color: Color(yearReviewHex: hex), lineHeight: 44, width: size.width - 40, alignment: .center, tracking: 4)
                .yearReviewGlow(hex, strength: 0.5)
                .at(20, size.height - Self.titleBand + 6)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    @ViewBuilder
    private func land(_ world: YearReviewWorld, _ window: YearReviewMapWindow) -> some View {
        let stats = context.stats
        let visited = Set(stats.countries.map(\.id))
        let detail: YearReviewWorld.Detail = window.longitudeSpan < 120 ? .fine : .coarse
        Group {
            YearReviewLandShape(world: world, window: window, detail: detail, except: visited)
                .fill(Color(yearReviewHex: 0x0D1238, opacity: 0.7))
            YearReviewLandShape(world: world, window: window, detail: detail, except: visited)
                .stroke(Color(yearReviewHex: 0x4C6FD8, opacity: 0.4), lineWidth: 0.8)
            ForEach(Array(stats.countries.enumerated()), id: \.element.id) { index, country in
                let hex = YearReviewNeonMap.countryHex(at: index)
                let shape = YearReviewLandShape(world: world, window: window, detail: detail, only: [country.id])
                shape.fill(Color(yearReviewHex: hex, opacity: 0.1))
                shape.stroke(Color(yearReviewHex: hex), lineWidth: 1.3)
                    .shadow(color: Color(yearReviewHex: hex, opacity: 0.8), radius: 2)
            }
        }
        .frame(width: mapSize.width, height: mapSize.height)
    }
}

/// The cities of one region by name, each with a point of light in its country's color and
/// its days, most days first.
struct YearReviewNeonCityList: View {
    var cities: [YearReviewStats.City]
    var stats: YearReviewStats
    var width: CGFloat
    var height: CGFloat

    var body: some View {
        let layout = YearReviewListLayout.make(count: cities.count, width: width, height: height)
        let shown = Array(cities.prefix(layout.shown))
        let font = layout.fontSize * 0.8
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: height)
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, city in
                let origin = layout.origin(index)
                let hex = YearReviewNeon.countryHex(city.countryCode, in: stats)
                HStack(alignment: .center, spacing: 12) {
                    Text(PlacesGeography.flagEmoji(forCountryCode: city.countryCode))
                        .font(.system(size: font * 0.8))
                        .fixedSize()
                    Text(city.name.uppercased())
                        .font(YearReviewFont.neon(font))
                        .tracking(1)
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    Spacer(minLength: 4)
                    Text(YearReviewCopyKey.citiesListDays.text(["days": YearReviewFormat.count(city.days)]).uppercased())
                        .font(YearReviewFont.neonBold(font * 0.9))
                        .foregroundStyle(Color(yearReviewHex: hex))
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(width: layout.columnWidth - 24, height: layout.rowHeight, alignment: .leading)
                .at(origin.x, origin.y)
            }
            if layout.hidden > 0 {
                let origin = layout.origin(layout.shown)
                Text(YearReviewCopyKey.citiesLegendMore.text(["count": YearReviewFormat.count(layout.hidden)]).uppercased())
                    .font(YearReviewFont.neon(font))
                    .tracking(2)
                    .foregroundStyle(YearReviewNeon.label)
                    .frame(width: layout.columnWidth - 24, height: layout.rowHeight, alignment: .leading)
                    .at(origin.x + font * 1.1 + 12, origin.y)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }
}

/// One point of light per city, a country's together, as many across as it takes.
struct YearReviewNeonDotGrid: View {
    var cities: [YearReviewStats.City]
    var stats: YearReviewStats
    var width: CGFloat
    var height: CGFloat

    var body: some View {
        if cities.count <= YearReviewDotGrid.namedLimit {
            named
        } else {
            grid
        }
    }

    /// A short list: bigger points, each with its city's name.
    private var named: some View {
        let columns = max(min(cities.count, Int(width / 150)), 1)
        let pitchX = width / CGFloat(columns)
        let dot: CGFloat = 70
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: height)
            ForEach(Array(cities.enumerated()), id: \.element.id) { index, city in
                let hex = YearReviewNeon.countryHex(city.countryCode, in: stats)
                let centerX = (CGFloat(index % columns) + 0.5) * pitchX
                let top = CGFloat(index / columns) * 150
                point(hex: hex, dot: dot)
                    .at(centerX - dot / 2, top)
                YearReviewLine(text: city.name.uppercased(), font: YearReviewFont.neon(20), color: YearReviewNeon.text,
                               lineHeight: 26, width: pitchX - 8, alignment: .center, tracking: 1.5)
                    .at(centerX - (pitchX - 8) / 2, top + dot + 12)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }

    private func point(hex: UInt32, dot: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color(yearReviewHex: hex, opacity: 0.16))
            Circle().stroke(Color(yearReviewHex: hex), lineWidth: 3)
                .yearReviewGlow(hex, strength: 0.6)
            Circle().fill(Color(yearReviewHex: hex, opacity: 0.9))
                .frame(width: dot * 0.36, height: dot * 0.36)
                .blur(radius: 1)
        }
        .frame(width: dot, height: dot)
    }

    private var grid: some View {
        var metrics = YearReviewCitiesModel.gridMetrics(count: cities.count, width: width, height: height)
        if metrics.dot > 70 {
            metrics.dot = 70
            metrics.gap = 26
        }
        let pitch = metrics.dot + metrics.gap
        let columns = metrics.columns
        let dot = metrics.dot
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: height)
            ForEach(Array(cities.enumerated()), id: \.element.id) { index, city in
                let hex = YearReviewNeon.countryHex(city.countryCode, in: stats)
                let x = CGFloat(index % columns) * pitch
                let y = CGFloat(index / columns) * pitch
                point(hex: hex, dot: dot)
                    .at(x, y)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }
}

// MARK: - Getting around

/// Chapter 4 in light: the air as one huge number, the ground as tubes of light per way
/// of travel, then steps and the flourish the scrapbook gives a medal.
struct YearReviewNeonGettingAroundFrame: View {
    var context: YearReviewStoryContext

    var body: some View {
        let model = YearReviewTransportModel(stats: context.stats, units: context.units)
        return YearReviewNeonPage {
            YearReviewNeonHeader(number: 4, line1: YearReviewCopyKey.transportTitleLine1.text(),
                                 line2: YearReviewCopyKey.transportTitleLine2.text())
            air(model).at(50, 400)
            ground(model).at(50, 920)
            tiles(model).at(50, 1610)
        }
    }

    // MARK: Air

    private func air(_ model: YearReviewTransportModel) -> some View {
        let pink = YearReviewPalette.neonPink
        return ZStack(alignment: .topLeading) {
            YearReviewNeonPanel(hex: pink)
                .frame(width: 980, height: 480)
            YearReviewLine(text: model.passHeader.uppercased(), font: YearReviewFont.neon(24), color: YearReviewNeon.label,
                           lineHeight: 30, width: 600, tracking: 4)
                .at(40, 34)
            if model.isConfirmed != nil {
                Text(model.stampText.uppercased())
                    .font(YearReviewFont.neonBold(22))
                    .tracking(3)
                    .foregroundStyle(Color(yearReviewHex: model.isConfirmed == true ? YearReviewPalette.neonGreen : YearReviewPalette.neonYellow))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .overlay(Capsule().stroke(Color(yearReviewHex: model.isConfirmed == true ? YearReviewPalette.neonGreen : YearReviewPalette.neonYellow), lineWidth: 2))
                    .fixedSize()
                    .frame(width: 300, alignment: .trailing)
                    .at(640, 26)
            }
            YearReviewLine(text: model.passLabel.uppercased(), font: YearReviewFont.neon(26), color: Color(yearReviewHex: 0xFFC3F2),
                           lineHeight: 34, width: 600, tracking: 3)
                .at(40, 96)
            YearReviewNeonDistanceText(text: model.passNumber, size: 186, hex: pink, glow: 1)
                .frame(width: 900, height: 190, alignment: .leading)
                .at(34, 124)
            HStack(alignment: .top, spacing: 46) {
                ForEach(model.passStats) { stat in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(stat.label.uppercased())
                            .font(YearReviewFont.neon(20))
                            .tracking(2)
                            .foregroundStyle(YearReviewNeon.label)
                        Text(stat.value)
                            .font(YearReviewFont.neonBold(44))
                            .foregroundStyle(Color(yearReviewHex: Self.statHex(stat.hex)))
                    }
                    .lineLimit(1)
                    .fixedSize()
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(model.stubLabel.uppercased())
                        .font(YearReviewFont.neon(20))
                        .tracking(2)
                        .foregroundStyle(YearReviewNeon.label)
                    Text(model.stubIsRoute ? "\(model.stubFrom) ⇄ \(model.stubTo)" : model.stubTitle)
                        .font(YearReviewFont.neonBold(44))
                        .foregroundStyle(Color(yearReviewHex: YearReviewPalette.neonCyan))
                        .yearReviewGlow(YearReviewPalette.neonCyan, strength: 0.5)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            }
            .frame(width: 900, alignment: .leading)
            .at(40, 338)
            if let note = model.airShareNote {
                YearReviewLine(text: note, font: YearReviewFont.neon(26), color: YearReviewNeon.text,
                               lineHeight: 34, width: 900)
                    .at(40, 430)
            }
        }
        .frame(width: 980, height: 480, alignment: .topLeading)
    }

    /// The pass's colors are ink on paper; on the night sky they go to light.
    private static func statHex(_ hex: UInt32) -> UInt32 {
        switch hex {
        case YearReviewPalette.penRed, YearReviewPalette.red, YearReviewPalette.deepRed: return YearReviewPalette.neonPink
        case YearReviewPalette.green: return YearReviewPalette.neonGreen
        default: return 0xFFFFFF
        }
    }

    // MARK: Ground

    private func ground(_ model: YearReviewTransportModel) -> some View {
        let rows = Array(model.rows.prefix(YearReviewTransportModel.maximumRows))
        return ZStack(alignment: .topLeading) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Text(model.groundTitle.uppercased())
                    .font(YearReviewFont.neon(26))
                    .tracking(4)
                    .foregroundStyle(YearReviewNeon.label)
                if context.units.showsBoth {
                    // Both units on one line here: the row is short, and they stay equals.
                    Text(model.groundNumber)
                        .font(YearReviewFont.neonBold(44))
                        .foregroundStyle(Color(yearReviewHex: YearReviewPalette.neonCyan))
                        .yearReviewGlow(YearReviewPalette.neonCyan, strength: 0.8)
                } else {
                    Text(model.groundNumber)
                        .font(YearReviewFont.neonBold(64))
                        .foregroundStyle(Color(yearReviewHex: YearReviewPalette.neonCyan))
                        .yearReviewGlow(YearReviewPalette.neonCyan, strength: 0.8)
                    Text(context.units.short)
                        .font(YearReviewFont.neon(30))
                        .foregroundStyle(Color(yearReviewHex: 0xBFF8FF))
                }
                Spacer(minLength: 8)
                if let delta = model.groundDelta {
                    Text(delta)
                        .font(YearReviewFont.neonBold(30))
                        .tracking(2)
                        .foregroundStyle(Color(yearReviewHex: delta.hasPrefix("-") || delta.hasPrefix("−") ? YearReviewPalette.neonPink : YearReviewPalette.neonGreen))
                }
            }
            .lineLimit(1)
            .frame(width: 960, height: 80, alignment: .leading)
            .at(10, 0)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                self.row(row)
                    .at(10, 100 + CGFloat(index) * 88)
            }
            // No footnote: it explains the scrapbook's hatching, and here the "Not sure"
            // row is a dashed tube that names itself.
        }
        .frame(width: 980, height: 660, alignment: .topLeading)
    }

    private func row(_ row: YearReviewTransportModel.Row) -> some View {
        let hex = YearReviewNeon.modeHex(row.modeID, fallback: row.hex)
        // Both units need a wider column for the two numbers, taken from the bar.
        let valueWidth: CGFloat = context.units.showsBoth ? 250 : 150
        let trackWidth = 630 - valueWidth
        let barWidth = max(CGFloat(row.share) * (trackWidth - 10), 10)
        return HStack(spacing: 18) {
            YearReviewModeIcon(modeID: row.modeID, symbol: row.symbol, size: 48, hex: hex)
                .yearReviewGlow(hex, strength: 0.4)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(YearReviewFont.neon(30))
                    .foregroundStyle(Color.white)
                Text(row.time)
                    .font(YearReviewFont.neon(20))
                    .foregroundStyle(YearReviewNeon.label)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: 190, alignment: .leading)
            ZStack(alignment: .leading) {
                if row.kind == .unidentified {
                    Capsule()
                        .stroke(Color(yearReviewHex: hex), style: StrokeStyle(lineWidth: 2.5, dash: [8, 7]))
                        .frame(width: barWidth, height: 18)
                } else {
                    Capsule()
                        .fill(Color(yearReviewHex: hex))
                        .frame(width: barWidth, height: 14)
                        .yearReviewGlow(hex, strength: 0.8)
                }
            }
            .frame(width: trackWidth, alignment: .leading)
            YearReviewNeonDistanceText(text: row.value, size: context.units.showsBoth ? 48 : 34, hex: hex,
                                       alignment: .trailing, glow: 0)
                .frame(width: valueWidth, alignment: .trailing)
        }
        .frame(width: 960, height: 72, alignment: .leading)
    }

    // MARK: Steps and the flourish

    private func tiles(_ model: YearReviewTransportModel) -> some View {
        HStack(spacing: 20) {
            tile(number: model.stickyNumber, lines: [model.stickyLabel] + (model.stickySince.map { [$0] } ?? []),
                 hex: YearReviewPalette.neonGreen)
            tile(number: model.medalNumber, lines: [model.medalCaption] + model.medalLines,
                 hex: YearReviewPalette.neonYellow)
        }
    }

    private func tile(number: String, lines: [String], hex: UInt32) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewNeonPanel(hex: hex, cornerRadius: 26, glow: 0.5)
                .frame(width: 480, height: 250)
            VStack(alignment: .leading, spacing: 6) {
                Text(number)
                    .font(YearReviewFont.neonBold(84))
                    .tracking(-2)
                    .foregroundStyle(Color(yearReviewHex: hex))
                    .yearReviewGlow(hex, strength: 0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                ForEach(Array(lines.prefix(3).enumerated()), id: \.offset) { index, line in
                    Text(index == 0 ? line.uppercased() : line)
                        .font(YearReviewFont.neon(index == 0 ? 22 : 24))
                        .tracking(index == 0 ? 3 : 0)
                        .foregroundStyle(index == 0 ? YearReviewNeon.text : YearReviewNeon.label)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .frame(width: 420, alignment: .leading)
            .at(32, 28)
        }
        .frame(width: 480, height: 250, alignment: .topLeading)
    }
}

// MARK: - Rhythm

/// Chapter 5 in light: the months as one line, the day as a ring of hours, the week as
/// seven tubes, the streak, and the sign-off.
struct YearReviewNeonOnFootFrame: View {
    var context: YearReviewStoryContext

    private static let green = YearReviewPalette.neonGreen

    var body: some View {
        let model = YearReviewFootModel(stats: context.stats, units: context.units)
        return YearReviewNeonPage {
            YearReviewNeonHeader(number: 5, line1: YearReviewCopyKey.footTitleLine1.text(),
                                 line2: YearReviewCopyKey.footTitleLine2.text())
            Group {
                if context.units.showsBoth {
                    YearReviewNeonDistanceText(text: model.totalNumber, size: 190, hex: Self.green, glow: 1)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 20) {
                        Text(model.totalNumber)
                            .font(YearReviewFont.neonBold(190))
                            .tracking(-7)
                            .foregroundStyle(Color(yearReviewHex: Self.green))
                            .yearReviewGlow(Self.green, strength: 1)
                        Text(context.units.short)
                            .font(YearReviewFont.neon(56))
                            .foregroundStyle(Color(yearReviewHex: 0xC8FFD6))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                }
            }
            .frame(width: 940, height: 200, alignment: .leading)
            .at(66, 400)
            YearReviewLine(text: model.totalCaption, font: YearReviewFont.neon(32), color: YearReviewNeon.text,
                           lineHeight: 42, width: 940)
                .at(70, 610)
            months(model).at(50, 690)
            tiles(model).at(50, 1260)
            lines(model).at(70, 1600)
        }
    }

    private static let floor: CGFloat = 400
    private static let tallest: CGFloat = 270

    private func months(_ model: YearReviewFootModel) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewNeonPanel(hex: Self.green, glow: 0.4)
                .frame(width: 980, height: 520)
            YearReviewLine(text: model.monthsLabel.uppercased(), font: YearReviewFont.neon(24), color: YearReviewNeon.label,
                           lineHeight: 30, width: 600, tracking: 4)
                .at(40, 32)
            if model.hasMonths {
                ForEach(0..<12, id: \.self) { month in
                    let height = max(CGFloat(model.monthHeights[month]) * Self.tallest, 6)
                    let isPeak = month == model.peakMonth
                    let hex = isPeak ? YearReviewPalette.neonPink : Self.green
                    let x = 60 + CGFloat(month) * 76
                    Capsule()
                        .fill(Color(yearReviewHex: hex, opacity: isPeak ? 1 : 0.8))
                        .frame(width: 26, height: height)
                        .yearReviewGlow(hex, strength: isPeak ? 0.9 : 0.45)
                        .at(x + 13, Self.floor - height)
                    YearReviewLine(text: model.monthInitials[month],
                                   font: isPeak ? YearReviewFont.neonBold(26) : YearReviewFont.neon(26),
                                   color: Color(yearReviewHex: isPeak ? YearReviewPalette.neonPink : 0x6F7FA8),
                                   lineHeight: 30, width: 52, alignment: .center)
                        .at(x, Self.floor + 22)
                }
                if let month = model.peakMonth {
                    let top = Self.floor - max(CGFloat(model.monthHeights[month]) * Self.tallest, 6)
                    let x = 60 + CGFloat(month) * 76
                    YearReviewLine(text: model.peakLabel.uppercased(), font: YearReviewFont.neonBold(26),
                                   color: Color(yearReviewHex: 0xFF8BE6), lineHeight: 32, width: 440,
                                   alignment: x > 500 ? .trailing : .leading, tracking: 1)
                        .at(x > 500 ? x + 52 - 440 : x, max(top - 48, 70))
                }
            } else {
                YearReviewLine(text: model.monthsEmpty, font: YearReviewFont.neon(32), color: YearReviewNeon.label,
                               lineHeight: 40, width: 900, alignment: .center)
                    .at(40, 220)
            }
        }
        .frame(width: 980, height: 520, alignment: .topLeading)
    }

    private func tiles(_ model: YearReviewFootModel) -> some View {
        HStack(spacing: 20) {
            if let steps = model.steps {
                tile(number: steps, caption: model.stepsCaption, hex: YearReviewPalette.neonCyan)
            }
            if let average = model.averageSteps {
                tile(number: average, caption: model.averageCaption, hex: YearReviewPalette.neonYellow)
            }
            if let best = model.bestDaySteps, let caption = model.bestDayCaption {
                tile(number: best, caption: caption, hex: YearReviewPalette.neonPink)
            }
        }
    }

    private func tile(number: String, caption: String, hex: UInt32) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewNeonPanel(hex: hex, cornerRadius: 24, glow: 0.45)
                .frame(width: 313, height: 280)
            VStack(alignment: .leading, spacing: 10) {
                Text(number)
                    .font(YearReviewFont.neonBold(68))
                    .tracking(-2)
                    .foregroundStyle(Color(yearReviewHex: hex))
                    .yearReviewGlow(hex, strength: 0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(caption.uppercased())
                    .font(YearReviewFont.neon(22))
                    .tracking(2)
                    .foregroundStyle(YearReviewNeon.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
            .frame(width: 265, alignment: .leading)
            .at(26, 70)
        }
        .frame(width: 313, height: 280, alignment: .topLeading)
    }

    private func lines(_ model: YearReviewFootModel) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if let walking = model.walkingLine {
                line(walking, icon: .walk, hex: Self.green)
            }
            if let running = model.runningLine {
                line(running, icon: .run, hex: 0xFF9E5C)
            }
        }
        .frame(width: 940, alignment: .leading)
    }

    private func line(_ text: String, icon: YearReviewIconName, hex: UInt32) -> some View {
        HStack(spacing: 18) {
            YearReviewIcon(name: icon, size: 54, hex: hex, lineWidth: 4)
                .yearReviewGlow(hex, strength: 0.5)
            Text(text)
                .font(YearReviewFont.neon(34))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

struct YearReviewNeonRhythmFrame: View {
    var context: YearReviewStoryContext

    private var stats: YearReviewStats { context.stats }

    var body: some View {
        let model = YearReviewRhythmModel(stats: stats, units: context.units)
        return YearReviewNeonPage {
            YearReviewNeonHeader(number: 6, line1: YearReviewCopyKey.rhythmTitleLine1.text(),
                                 line2: YearReviewCopyKey.rhythmTitleLine2.text())
            YearReviewNeonMonths(stats: stats, units: context.units)
                .at(40, 400)
            middle(model).at(50, 760)
            streak(model).at(70, 1330)
            closer(model)
        }
    }

    @ViewBuilder
    private func middle(_ model: YearReviewRhythmModel) -> some View {
        HStack(spacing: 20) {
            if model.hasRhythm, let rhythm = stats.rhythm {
                clock(model, hours: rhythm.hourShares)
                week(model)
            } else {
                bigStat(number: model.streakNumber, word: model.streakWord, caption: model.streakCaption,
                        hex: 0xFF9E5C)
                bigStat(number: model.activeNumber, word: model.activeWord, caption: model.activeShareText,
                        hex: YearReviewPalette.neonCyan)
            }
        }
    }

    private func clock(_ model: YearReviewRhythmModel, hours: [Double]) -> some View {
        let amber = YearReviewPalette.neonYellow
        return ZStack(alignment: .topLeading) {
            YearReviewNeonPanel(hex: amber, glow: 0.4)
                .frame(width: 480, height: 520)
            YearReviewNeonHourRing(shares: hours, busiest: model.busiestHour)
                .frame(width: 360, height: 360)
                .at(60, 40)
            YearReviewLine(text: model.clockCaption, font: YearReviewFont.neonBold(32),
                           color: Color(yearReviewHex: amber), lineHeight: 42, width: 440, alignment: .center)
                .yearReviewGlow(amber, strength: 0.4)
                .at(20, 440)
        }
        .frame(width: 480, height: 520, alignment: .topLeading)
    }

    private func week(_ model: YearReviewRhythmModel) -> some View {
        let cyan = YearReviewPalette.neonCyan
        let pink = YearReviewPalette.neonPink
        return ZStack(alignment: .topLeading) {
            YearReviewNeonPanel(hex: cyan, glow: 0.4)
                .frame(width: 480, height: 520)
            YearReviewLine(text: model.weekLabel.uppercased(), font: YearReviewFont.neon(20), color: YearReviewNeon.label,
                           lineHeight: 26, width: 440, alignment: .center, tracking: 3)
                .at(20, 30)
            ForEach(0..<7, id: \.self) { day in
                let height = day < model.weekdayHeights.count ? max(CGFloat(model.weekdayHeights[day]) * 250, 6) : 6
                let isBusy = day == model.busiestWeekday
                let hex = isBusy ? pink : cyan
                let x = 46 + CGFloat(day) * 58
                Capsule()
                    .fill(Color(yearReviewHex: hex, opacity: isBusy ? 1 : 0.75))
                    .frame(width: 22, height: height)
                    .yearReviewGlow(hex, strength: isBusy ? 0.9 : 0.4)
                    .at(x + 8, 360 - height)
                YearReviewLine(text: day < model.weekdayInitials.count ? model.weekdayInitials[day] : "",
                               font: isBusy ? YearReviewFont.neonBold(26) : YearReviewFont.neon(26),
                               color: Color(yearReviewHex: isBusy ? pink : 0x6F7FA8),
                               lineHeight: 30, width: 38, alignment: .center)
                    .at(x, 376)
            }
            if model.weekdayHeights.indices.contains(model.busiestWeekday) {
                let height = max(CGFloat(model.weekdayHeights[model.busiestWeekday]) * 250, 6)
                YearReviewLine(text: model.busiestShare, font: YearReviewFont.neonBold(28),
                               color: Color(yearReviewHex: pink), lineHeight: 34, width: 100, alignment: .center)
                    .at(46 + CGFloat(model.busiestWeekday) * 58 + 19 - 50, 360 - height - 44)
            }
            YearReviewLine(text: model.weekCaption, font: YearReviewFont.neon(24), color: YearReviewNeon.text,
                           lineHeight: 32, width: 440, alignment: .center)
                .at(20, 440)
        }
        .frame(width: 480, height: 520, alignment: .topLeading)
    }

    private func bigStat(number: String, word: String, caption: String, hex: UInt32) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewNeonPanel(hex: hex, glow: 0.4)
                .frame(width: 480, height: 520)
            VStack(spacing: 10) {
                Text(number)
                    .font(YearReviewFont.neonBold(170))
                    .tracking(-6)
                    .foregroundStyle(Color(yearReviewHex: hex))
                    .yearReviewGlow(hex, strength: 1)
                Text(word.uppercased())
                    .font(YearReviewFont.neon(30))
                    .tracking(3)
                    .foregroundStyle(Color.white)
                Text(caption)
                    .font(YearReviewFont.neon(26))
                    .foregroundStyle(YearReviewNeon.label)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: 440)
            .at(20, 110)
        }
        .frame(width: 480, height: 520, alignment: .topLeading)
    }

    @ViewBuilder
    private func streak(_ model: YearReviewRhythmModel) -> some View {
        let orange: UInt32 = 0xFF9E5C
        if model.hasRhythm {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    Text(model.streakNumber)
                        .font(YearReviewFont.neonBold(96))
                        .foregroundStyle(Color(yearReviewHex: orange))
                        .yearReviewGlow(orange, strength: 0.9)
                    Text(model.streakLabel)
                        .font(YearReviewFont.neon(32))
                        .foregroundStyle(YearReviewNeon.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                YearReviewTicksShape(count: min(max(model.streakDays, 0), YearReviewStreakTicks.maximumTicks), lastOnly: false)
                    .fill(Color(yearReviewHex: orange, opacity: 0.85))
                    .frame(width: 940, height: 46)
                    .yearReviewGlow(orange, strength: 0.35)
                Text(model.activeLine)
                    .font(YearReviewFont.neon(24))
                    .foregroundStyle(YearReviewNeon.label)
            }
            .frame(width: 940, alignment: .leading)
        } else if let home = model.homeNumber {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Text(home)
                    .font(YearReviewFont.neonBold(96))
                    .foregroundStyle(Color(yearReviewHex: YearReviewPalette.neonPink))
                    .yearReviewGlow(YearReviewPalette.neonPink, strength: 0.9)
                Text(model.homeLabel)
                    .font(YearReviewFont.neon(32))
                    .foregroundStyle(YearReviewNeon.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .frame(width: 940, alignment: .leading)
        }
    }

    private func closer(_ model: YearReviewRhythmModel) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                YearReviewNeonGlowLine(text: model.closerLine1, hex: YearReviewPalette.neonCyan, size: 96, width: 520)
                YearReviewNeonGlowLine(text: model.closerLine2, hex: YearReviewPalette.neonPink, size: 96, width: 520)
            }
            .at(66, 1600)
            VStack(alignment: .leading, spacing: 8) {
                Text(model.listTitle.uppercased())
                    .font(YearReviewFont.neonBold(24))
                    .tracking(3)
                    .foregroundStyle(Color(yearReviewHex: YearReviewPalette.neonYellow))
                ForEach(model.list) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.isDone ? "checkmark.square.fill" : "square")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Color(yearReviewHex: item.isDone ? YearReviewPalette.neonGreen : YearReviewPalette.neonLabel))
                        Text(item.text)
                            .font(YearReviewFont.neon(24))
                            .foregroundStyle(YearReviewNeon.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
            }
            .frame(width: 380, alignment: .leading)
            .at(640, 1610)
        }
    }
}

/// Twenty-four wedges round a ring, midnight at the top, each as long as the share of
/// moving done in that hour; the busiest lit.
struct YearReviewNeonHourRing: View {
    var shares: [Double]
    var busiest: Int

    var body: some View {
        let most = shares.max() ?? 0
        return ZStack {
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: 1.5)
                .padding(70)
            ForEach(0..<24, id: \.self) { hour in
                let value = hour < shares.count && most > 0 ? shares[hour] / most : 0
                let isBusy = hour == busiest
                let hex = isBusy ? YearReviewPalette.neonYellow : YearReviewPalette.neonViolet
                YearReviewNeonWedge(hour: hour, length: CGFloat(value))
                    .fill(Color(yearReviewHex: hex, opacity: isBusy ? 1 : 0.35 + 0.5 * value))
                    .yearReviewGlow(hex, strength: isBusy ? 0.9 : 0.2)
            }
            ForEach([0, 6, 12, 18], id: \.self) { hour in
                YearReviewLine(text: YearReviewFormat.hourLabel(hour), font: YearReviewFont.neon(20),
                               color: YearReviewNeon.label, lineHeight: 24, width: 70, alignment: .center)
                    .offset(Self.labelOffset(hour))
            }
        }
    }

    private static func labelOffset(_ hour: Int) -> CGSize {
        let angle = Double(hour) / 24 * 2 * .pi - .pi / 2
        return CGSize(width: cos(angle) * 48, height: sin(angle) * 48)
    }
}

struct YearReviewNeonWedge: Shape {
    var hour: Int
    /// 0...1 of the way from the inner ring to the outer edge.
    var length: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * 0.42
        let reach = inner + (outer - inner) * max(length, 0.04)
        let start = Angle(degrees: Double(hour) * 15 - 90 + 1.2)
        let end = Angle(degrees: Double(hour + 1) * 15 - 90 - 1.2)
        var path = Path()
        path.addArc(center: center, radius: inner, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: reach, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}
