import SwiftUI
import UIKit

/// The outline of a postage stamp: a rectangle with a row of bites along every edge.
struct StampPerforationShape: Shape {
    var holeRadius: CGFloat = 7
    var pitch: CGFloat = 20

    func path(in rect: CGRect) -> Path {
        var holes = Path()
        var x = rect.minX + pitch / 2
        while x < rect.maxX {
            holes.addEllipse(in: CGRect(x: x - holeRadius, y: rect.minY - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
            holes.addEllipse(in: CGRect(x: x - holeRadius, y: rect.maxY - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
            x += pitch
        }
        var y = rect.minY + pitch / 2
        while y < rect.maxY {
            holes.addEllipse(in: CGRect(x: rect.minX - holeRadius, y: y - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
            holes.addEllipse(in: CGRect(x: rect.maxX - holeRadius, y: y - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
            y += pitch
        }
        return Path(rect).subtracting(holes)
    }
}

/// A perforated postage stamp: cream border, a colored field, and whatever is printed on it.
struct StampView<Content: View>: View {
    var width: CGFloat
    var height: CGFloat
    var hex: UInt32
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            StampPerforationShape()
                .fill(Color(yearReviewHex: YearReviewPalette.card))
                .shadow(color: Color.black.opacity(0.22), radius: 5, x: 0, y: 6)
            Rectangle()
                .fill(Color(yearReviewHex: hex))
                .padding(16)
            content()
        }
        .frame(width: width, height: height)
    }
}

/// A cancellation mark: two rings with two lines of text, and three wavy bars.
struct PostmarkView: View {
    var top: String
    var bottom: String
    var hex: UInt32 = YearReviewPalette.postmark
    /// Radius of the outer ring; the mark is `radius * 2 + 20` tall.
    var radius: CGFloat = 48
    var waveLength: CGFloat = 240

    private var height: CGFloat { radius * 2 + 24 }
    private var width: CGFloat { radius * 2 + 24 + waveLength }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: height)
            PostmarkLines(radius: radius, waveLength: waveLength)
                .stroke(Color(yearReviewHex: hex), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .frame(width: width, height: height)
            VStack(spacing: 0) {
                YearReviewLine(text: top.uppercased(), font: YearReviewFont.number(20), color: Color(yearReviewHex: hex),
                               lineHeight: 22, width: radius * 1.45, alignment: .center)
                YearReviewLine(text: bottom.uppercased(), font: YearReviewFont.caps(16), color: Color(yearReviewHex: hex),
                               lineHeight: 20, width: radius * 1.45, alignment: .center)
            }
            .frame(width: radius * 2, height: radius * 2)
            .offset(x: 12, y: 12)
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }
}

private struct PostmarkLines: Shape {
    var radius: CGFloat
    var waveLength: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.minX + radius + 12, y: rect.midY)
        var path = Path()
        path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        let inner = radius - 10
        path.addEllipse(in: CGRect(x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2))
        let startX = center.x + radius + 12
        let waves = max(Int(waveLength / 60), 1)
        for row in -1...1 {
            let y = center.y + CGFloat(row) * 20
            var x = startX
            path.move(to: CGPoint(x: x, y: y))
            for _ in 0..<waves {
                path.addQuadCurve(to: CGPoint(x: x + 30, y: y - 7), control: CGPoint(x: x + 15, y: y - 14))
                path.addQuadCurve(to: CGPoint(x: x + 60, y: y), control: CGPoint(x: x + 45, y: y))
                x += 60
            }
        }
        return path.yearReviewRough(frequency: 0.06, amplitude: 1.5, seed: 9, step: 6)
    }
}

/// An instant photo: white card, picture, a handwritten caption with a heart.
struct PolaroidView: View {
    var image: UIImage?
    var caption: String
    /// Size of the picture itself; the card adds 20 pt at the sides and top and 78 below.
    var pictureSize: CGSize
    /// Colors the stand-in postcard when there is no photo.
    var placeholderHex: UInt32 = YearReviewPalette.blue
    var seed: UInt64 = 1

    var cardSize: CGSize {
        CGSize(width: pictureSize.width + 40, height: pictureSize.height + 98)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Color(yearReviewHex: YearReviewPalette.photoPaper))
                .frame(width: cardSize.width, height: cardSize.height)
                .shadow(color: YearReviewPalette.shadowColor(0.28), radius: 14, x: 0, y: 14)
            picture
                .frame(width: pictureSize.width, height: pictureSize.height)
                .clipped()
                .offset(x: 20, y: 20)
            captionRow
                .frame(width: cardSize.width, height: 60)
                .offset(x: 0, y: pictureSize.height + 28)
        }
        .frame(width: cardSize.width, height: cardSize.height, alignment: .topLeading)
    }

    @ViewBuilder private var picture: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: pictureSize.width, height: pictureSize.height)
                .saturation(1.08)
                .contrast(1.04)
        } else {
            YearReviewPostcardPlaceholder(name: caption, size: pictureSize, hex: placeholderHex, seed: seed)
        }
    }

    private var captionRow: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(caption)
                .font(YearReviewFont.hand(44))
                .foregroundStyle(Color(yearReviewHex: 0x2B2520))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            YearReviewHeart()
                .stroke(Color(yearReviewHex: 0x2B2520), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                .frame(width: 36, height: 36)
        }
        .padding(.horizontal, 24)
    }
}

/// What a polaroid shows for a city with no photo: a little painted postcard with the
/// city's name lettered across it, so the frame never has a hole.
struct YearReviewPostcardPlaceholder: View {
    var name: String
    var size: CGSize
    var hex: UInt32
    var seed: UInt64

    var body: some View {
        ZStack {
            Color(yearReviewHex: 0xF4EEDD)
            YearReviewWash(shape: PostcardSky(), hex: 0xF2C27A, edge: 0, opacity: 0.75)
            YearReviewWash(shape: PostcardSun(), hex: 0xE9813A, fine: true, edge: 2, opacity: 0.9)
            YearReviewWash(shape: PostcardHills(seed: seed, lift: 0.0), hex: hex, edge: 2.5, opacity: 0.85)
            YearReviewWash(shape: PostcardHills(seed: seed &+ 17, lift: 0.14), hex: YearReviewPalette.darker(hex, by: 0.25),
                           fine: true, edge: 2.5, opacity: 0.9)
            Text(name)
                .font(YearReviewFont.marker(min(size.height * 0.24, 76)))
                .foregroundStyle(Color(yearReviewHex: YearReviewPalette.card))
                .shadow(color: Color.black.opacity(0.35), radius: 0, x: 3, y: 3)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.35)
                .rotationEffect(.degrees(-4))
                .padding(.horizontal, 22)
                .offset(y: -size.height * 0.08)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

private struct PostcardSky: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.72))
    }
}

private struct PostcardSun: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.height * 0.17
        let center = CGPoint(x: rect.minX + rect.width * 0.76, y: rect.minY + rect.height * 0.3)
        return Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            .yearReviewRough(frequency: 0.05, amplitude: 2, seed: 3, step: 6)
    }
}

private struct PostcardHills: Shape {
    var seed: UInt64
    /// How much lower this ridge sits, as a share of the height.
    var lift: Double

    func path(in rect: CGRect) -> Path {
        var random = YearReviewRandom(seed: seed)
        let count = 6
        var path = Path()
        path.move(to: CGPoint(x: rect.minX - 10, y: rect.maxY + 10))
        var previous = CGPoint(x: rect.minX - 10, y: rect.minY + rect.height * CGFloat(0.62 + lift))
        path.addLine(to: previous)
        for index in 1...count {
            let x = rect.minX + rect.width * CGFloat(index) / CGFloat(count) + 10
            let y = rect.minY + rect.height * CGFloat(random.range(0.44, 0.7) + lift)
            let control = CGPoint(x: (previous.x + x) / 2, y: min(previous.y, y) - rect.height * CGFloat(random.range(0.02, 0.12)))
            path.addQuadCurve(to: CGPoint(x: x, y: y), control: control)
            previous = CGPoint(x: x, y: y)
        }
        path.addLine(to: CGPoint(x: rect.maxX + 10, y: rect.maxY + 10))
        path.closeSubpath()
        return path
    }
}
