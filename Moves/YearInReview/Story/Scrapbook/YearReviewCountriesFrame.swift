import SwiftUI

/// Chapter 2: where the days went. One country gets a single big card; two or more get
/// the top two side by side, and the rest become passport stamps.
struct YearReviewCountriesFrame: View {
    var context: YearReviewStoryContext

    private var stats: YearReviewStats { context.stats }

    var body: some View {
        let model = YearReviewCountriesModel(stats: stats)
        return YearReviewScrapbookPage {
            YearReviewChapterHeader(
                number: 2, tint: .mint,
                line1: YearReviewCopyKey.countriesTitleLine1.text(), line2: YearReviewCopyKey.countriesTitleLine2.text(),
                titleSize: 112, tapeRotation: -4, brush: nil)
            if model.layout != .empty {
                sideNote(model)
            }
            cards(model)
            takeaway(model)
            if model.layout != .empty {
                yearBar(model)
            }
            stamps(model)
            doodle(model)
        }
    }

    // MARK: Note beside the title

    private func sideNote(_ model: YearReviewCountriesModel) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewSVGShape(data: "M300 30 C 360 90, 330 170, 250 200 M262 176 l-14 24 26 4",
                               viewBox: CGSize(width: 380, height: 230))
                .stroke(YearReviewPalette.inkColor, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .frame(width: 380, height: 230)
            VStack(spacing: 2) {
                YearReviewLine.hand(model.noteLine1, 40, width: 320, alignment: .center)
                YearReviewLine.hand(model.noteLine2, 40, width: 320, alignment: .center)
            }
            .at(36, 36, rotate: 6)
        }
        .frame(width: 380, height: 230, alignment: .topLeading)
        .at(640, 140)
    }

    // MARK: Cards

    @ViewBuilder
    private func cards(_ model: YearReviewCountriesModel) -> some View {
        switch model.layout {
        case .empty:
            YearReviewCard(edge: .torn)
                .frame(width: 900, height: 420)
                .at(90, 560, rotate: -1.5)
            YearReviewDoodle(kind: .suitcase, width: 220)
                .at(430, 620, rotate: -3)
        case .single:
            if let card = model.cards.first {
                YearReviewCountryCard(card: card, context: context, width: 800, doodleSide: true)
                    .at(140, 500, rotate: -1.5)
                flag(card.country.id, width: 230, height: 150)
                    .at(220, 424, rotate: -6)
                YearReviewTape(tint: .kraft, width: 130, height: 44)
                    .at(262, 410, rotate: -14)
            }
        case .versus:
            if model.cards.count >= 2 {
                YearReviewCountryCard(card: model.cards[0], context: context, width: 470, doodleSide: false)
                    .at(36, 490, rotate: -2.5)
                flag(model.cards[0].country.id, width: 210, height: 140)
                    .at(118, 418, rotate: -6)
                YearReviewTape(tint: .kraft, width: 130, height: 44)
                    .at(150, 406, rotate: -14)
                YearReviewCountryCard(card: model.cards[1], context: context, width: 470, doodleSide: true)
                    .at(574, 520, rotate: 2.2)
                flag(model.cards[1].country.id, width: 210, height: 140)
                    .at(660, 448, rotate: 5)
                YearReviewTape(tint: .blue, width: 130, height: 44)
                    .at(810, 436, rotate: 12)
                versusBadge
                    .at(478, 800, rotate: -8)
            }
        }
    }

    /// The flag as the system draws it, on a slip of paper: every country has one, and
    /// none has to be drawn by hand.
    private func flag(_ code: String, width: CGFloat, height: CGFloat) -> some View {
        let emoji = PlacesGeography.flagEmoji(forCountryCode: code)
        return ZStack {
            Rectangle()
                .fill(YearReviewPalette.cardColor)
                .shadow(color: Color.black.opacity(0.25), radius: 4, x: 0, y: 4)
            if emoji.isEmpty {
                YearReviewIcon(name: .globe, size: height * 0.7, hex: YearReviewPalette.softInk)
            } else {
                // Blown up past its waving edges and cut square, so it reads as a printed
                // flag glued to the page, like the mockup's.
                Text(emoji)
                    .font(.system(size: height * 1.9))
                    .fixedSize()
                    .frame(width: width, height: height)
                    .clipped()
                    .saturation(0.92)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .shadow(color: Color.black.opacity(0.25), radius: 4, x: 0, y: 4)
    }

    private var versusBadge: some View {
        ZStack {
            RoughRectangle(cornerRadius: 60, seed: 5)
                .fill(YearReviewPalette.inkColor)
                .shadow(color: Color.black.opacity(0.25), radius: 5, x: 0, y: 6)
            YearReviewLine.marker(YearReviewCopyKey.countriesVs.text(), 54,
                                  color: Color(yearReviewHex: YearReviewPalette.highlighter), width: 100, alignment: .center)
        }
        .frame(width: 120, height: 120)
    }

    // MARK: Takeaway and the year bar

    private func takeaway(_ model: YearReviewCountriesModel) -> some View {
        ZStack(alignment: .topLeading) {
            BrushStroke(seed: 5)
                .fill(Color(yearReviewHex: YearReviewPalette.highlighter, opacity: 0.7))
                .frame(width: 940, height: 92)
                .at(70, 1228, rotate: -1.2)
            YearReviewLine.hand(model.takeaway, 58, width: 880, alignment: .center)
                .frame(width: 1000)
                .at(40, 1244, rotate: -1.2)
        }
    }

    private func yearBar(_ model: YearReviewCountriesModel) -> some View {
        ZStack(alignment: .topLeading) {
            YearReviewLine.hand(model.barTitle, 38, color: YearReviewPalette.softInkColor)
                .at(60, 1332)
            YearReviewYearBar(segments: model.segments)
                .frame(width: 968, height: 74)
                .at(56, 1384)
            if let caption = model.barCaption {
                YearReviewLine.hand(caption, 32, color: YearReviewPalette.softInkColor, width: 960)
                    .at(56, 1466)
            }
        }
    }

    // MARK: Stamps

    @ViewBuilder
    private func stamps(_ model: YearReviewCountriesModel) -> some View {
        if !model.stamps.isEmpty {
            let slots = model.stamps.count + (model.moreStamps == nil ? 0 : 1)
            let pitch: CGFloat = slots <= 5 ? 196 : (1080 - 92 - 176) / CGFloat(slots - 1)
            YearReviewLine.marker(model.stampsTitle, 46, width: 760)
                .at(60, 1506, rotate: -1.5)
            ForEach(Array(model.stamps.enumerated()), id: \.element.id) { index, stamp in
                YearReviewPassportStamp(stamp: stamp, world: context.world)
                    .at(46 + pitch * CGFloat(index), 1630 + (index % 2 == 1 ? 26 : 0), rotate: Self.stampTilts[index % Self.stampTilts.count])
            }
            if let more = model.moreStamps {
                YearReviewLine.hand(more, 52, color: YearReviewPalette.softInkColor, width: 170, alignment: .center)
                    .at(46 + pitch * CGFloat(model.stamps.count), 1716, rotate: -5)
            }
            if model.stamps.count >= 2, !model.postmarkTop.isEmpty {
                PostmarkView(top: model.postmarkTop, bottom: String(stats.year), hex: YearReviewPalette.ink, radius: 52)
                    .opacity(0.6)
                    .at(46 + pitch * 1.3, 1584)
            }
        }
    }

    private static let stampTilts: [Double] = [-5, 4, -3, 6, -4, 5]

    @ViewBuilder
    private func doodle(_ model: YearReviewCountriesModel) -> some View {
        if model.layout != .empty {
            YearReviewDoodle(kind: model.showsPho ? .pho : .suitcase, width: model.showsPho ? 160 : 130)
                .at(model.showsPho ? 850 : 880, model.showsPho ? 1470 : 1478, rotate: 6)
        }
    }
}

/// One country's card: name, days, cities, share of the year, and its longest stays.
struct YearReviewCountryCard: View {
    var card: YearReviewCountriesModel.Card
    var context: YearReviewStoryContext
    var width: CGFloat
    /// Room for a small drawing beside the name (the mockup's bridge on the second card).
    var doodleSide: Bool

    static let height: CGFloat = 680

    private var inkHex: UInt32 { YearReviewPalette.countryInk(at: card.index) }
    private var colorHex: UInt32 { YearReviewPalette.countryColor(at: card.index) }
    private var inner: CGFloat { width - 76 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            YearReviewCard(edge: .torn, seed: UInt32(card.index) &+ 2, shadowRadius: 15, shadowY: 18, shadowOpacity: 0.25)
                .frame(width: width, height: Self.height)
            silhouette
            if doodleSide, showsBridge {
                YearReviewDoodle(kind: .bridge, width: 190)
                    .at(width - 216, 96)
            }
            text
                .at(38, 120)
        }
        .frame(width: width, height: Self.height, alignment: .topLeading)
    }

    /// The bridge belongs to one city; it is drawn only for a card that city leads.
    private var showsBridge: Bool {
        card.country.id == "US" && (card.topCityName ?? "").localizedCaseInsensitiveContains("San Francisco")
    }

    @ViewBuilder private var silhouette: some View {
        if YearReviewCountrySilhouette.has(card.country.id, world: context.world) {
            YearReviewWash(shape: YearReviewCountrySilhouette(world: context.world, code: card.country.id),
                           hex: colorHex, fine: true, edge: 2, opacity: 0.22)
                .frame(width: 220, height: 220)
                .at(width - 236, Self.height - 250)
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 0) {
            YearReviewLine.marker(YearReviewFormat.countryTitle(card.country), 60, color: Color(yearReviewHex: inkHex), lineHeight: 1.0,
                                  width: doodleSide && showsBridge ? inner - 200 : inner)
            HStack(alignment: .bottom, spacing: 14) {
                YearReviewLine.number(card.days, 200)
                YearReviewLine.hand(card.daysWord, 60)
                    .padding(.bottom, 22)
            }
            .frame(width: inner, alignment: .leading)
            .padding(.top, 6)
            YearReviewRoughLine(seed: 7)
                .stroke(YearReviewPalette.inkColor.opacity(0.35), lineWidth: 2)
                .frame(width: inner, height: 4)
                .padding(.top, 18)
                .padding(.bottom, 14)
            metric(icon: .pin, number: card.cities, word: card.citiesWord,
                   highlight: card.highlightsCities ? YearReviewPalette.skyHighlighter : nil, seed: 8)
            metric(icon: .clock, number: card.share, word: YearReviewCopyKey.countriesShareOfYear.text(),
                   highlight: card.highlightsShare ? YearReviewPalette.highlighter : nil, seed: 3)
                .padding(.top, 10)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(card.cityLines, id: \.self) { line in
                    YearReviewLine.hand(line, 38, color: YearReviewPalette.softInkColor, lineHeight: 1.12, width: inner)
                }
            }
            .padding(.top, 24)
        }
        .frame(width: inner, alignment: .leading)
    }

    private func metric(icon: YearReviewIconName, number: String, word: String, highlight: UInt32?, seed: Int) -> some View {
        HStack(alignment: .center, spacing: 14) {
            YearReviewIcon(name: icon, size: 48, hex: inkHex)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                YearReviewLine.number(number, 64)
                YearReviewLine.hand(word, 44)
            }
            .padding(.horizontal, 8)
            .background {
                if let highlight {
                    BrushStroke(seed: seed)
                        .fill(Color(yearReviewHex: highlight, opacity: 0.82))
                        .padding(.horizontal, -14)
                        .padding(.vertical, -4)
                }
            }
        }
        .frame(width: inner, height: 66, alignment: .leading)
    }
}

/// The year as one bar: the top countries by name, the others as one gold piece, and the
/// days no country has a long stay for hatched.
struct YearReviewYearBar: View {
    var segments: [YearReviewCountriesModel.Segment]

    var body: some View {
        GeometryReader { proxy in
            let frames = Self.frames(segments, in: proxy.size)
            ZStack(alignment: .topLeading) {
                ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                    piece(segment, frame: frames[index])
                }
                RoughRectangle(seed: 9)
                    .stroke(YearReviewPalette.inkColor, lineWidth: 3)
            }
        }
    }

    static func frames(_ segments: [YearReviewCountriesModel.Segment], in size: CGSize) -> [CGRect] {
        var x: CGFloat = 0
        var result: [CGRect] = []
        for segment in segments {
            let width = size.width * CGFloat(segment.share)
            result.append(CGRect(x: x + 2, y: 4, width: max(width - 4, 1), height: max(size.height - 8, 1)))
            x += width
        }
        return result
    }

    @ViewBuilder
    private func piece(_ segment: YearReviewCountriesModel.Segment, frame: CGRect) -> some View {
        switch segment.kind {
        case .country(let index):
            ZStack {
                YearReviewWash(shape: RoundedRectangle(cornerRadius: 6), hex: index == 0 ? YearReviewPalette.red : YearReviewPalette.blue,
                               fine: true, edge: 2)
                label(segment, width: frame.width)
            }
            .frame(width: frame.width, height: frame.height)
            .at(frame.minX, frame.minY)
        case .others:
            YearReviewWash(shape: RoundedRectangle(cornerRadius: 6), hex: YearReviewPalette.gold, fine: true, edge: 2)
                .frame(width: frame.width, height: frame.height)
                .at(frame.minX, frame.minY)
        case .rest:
            YearReviewHatch(spacing: 10)
                .stroke(YearReviewPalette.inkColor.opacity(0.35), lineWidth: 3)
                .frame(width: frame.width, height: frame.height)
                .clipped()
                .at(frame.minX, frame.minY)
        }
    }

    @ViewBuilder
    private func label(_ segment: YearReviewCountriesModel.Segment, width: CGFloat) -> some View {
        // The full label when it fits at a readable size, else only the days, else nothing.
        let full = CGFloat(segment.label.count) * 15
        if width > min(full, 170) + 20 {
            YearReviewLine(text: segment.label.uppercased(), font: YearReviewFont.number(36), color: .white,
                           lineHeight: 40, width: width - 16, alignment: .center, minimumScale: 0.6)
        } else if width > 60 {
            YearReviewLine(text: segment.shortLabel, font: YearReviewFont.number(36), color: .white,
                           lineHeight: 40, width: width - 10, alignment: .center, minimumScale: 0.6)
        }
    }
}

/// Diagonal pen hatching across a rect; clip it to the shape it fills.
struct YearReviewHatch: Shape {
    var spacing: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard spacing > 1 else { return path }
        var offset = -rect.height
        while offset < rect.width {
            path.move(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + offset + rect.height, y: rect.minY))
            offset += spacing
        }
        return path
    }
}

/// A perforated stamp for a country (its outline, or its flag when the borders do not
/// have it) or for a city (a map pin).
struct YearReviewPassportStamp: View {
    var stamp: YearReviewCountriesModel.Stamp
    var world: YearReviewWorld?

    var body: some View {
        StampView(width: 176, height: 214, hex: stamp.hex) {
            VStack(spacing: 2) {
                art
                    .frame(width: 116, height: 96)
                YearReviewLine(text: stamp.days.uppercased(), font: YearReviewFont.number(40), color: YearReviewPalette.cardColor,
                               lineHeight: 38, width: 136, alignment: .center)
                YearReviewLine(text: stamp.name.uppercased(), font: YearReviewFont.caps(21), color: YearReviewPalette.cardColor,
                               lineHeight: 26, width: 136, alignment: .center, tracking: 1.5)
            }
            .padding(.top, 6)
        }
    }

    @ViewBuilder private var art: some View {
        if let code = stamp.countryCode {
            if YearReviewCountrySilhouette.has(code, world: world) {
                YearReviewCountrySilhouette(world: world, code: code)
                    .fill(YearReviewPalette.cardColor.opacity(0.92))
            } else {
                Text(PlacesGeography.flagEmoji(forCountryCode: code))
                    .font(.system(size: 72))
                    .fixedSize()
            }
        } else {
            YearReviewIcon(name: .pin, size: 88, hex: YearReviewPalette.card, lineWidth: 4.5)
        }
    }
}
