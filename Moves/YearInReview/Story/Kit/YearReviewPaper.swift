import SwiftUI
import UIKit

/// The pre-rendered textures in `Assets.xcassets/YearReview`. Each is looked up once; a
/// missing texture leaves its layer out instead of hiding what it would have masked.
enum YearReviewTexture: String {
    /// Fine speckle and fibres, multiplied over a whole frame (512 pt tile).
    case paperGrain = "YearReviewPaperGrain"
    /// Slow tan blotches, stretched over a whole frame.
    case paperStain = "YearReviewPaperStain"
    /// Pools and thin patches for a watercolor wash (512 pt tile, alpha only).
    case washMottle = "YearReviewWashMottle"
    /// The same at half the size, for map land and small shapes.
    case washMottleFine = "YearReviewWashMottleFine"

    private static var known: [String: Bool] = [:]
    private static let lock = NSLock()

    var isAvailable: Bool {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if let found = Self.known[rawValue] { return found }
        let found = UIImage(named: rawValue) != nil
        Self.known[rawValue] = found
        return found
    }

    var tile: some View {
        Image(rawValue).resizable(resizingMode: .tile)
    }
}

/// The cream paper every scrapbook frame is glued to.
struct YearReviewPaperBackground: View {
    var body: some View {
        Color(yearReviewHex: YearReviewPalette.paper)
    }
}

/// Stains and grain, multiplied over the finished frame so cards, tape, and photos all
/// sit in the same paper (the mockups' `.grain` layer).
struct YearReviewPaperGrain: View {
    var body: some View {
        ZStack {
            if YearReviewTexture.paperStain.isAvailable {
                // At full strength the blotches read as dirt on the cards and photos.
                Image(YearReviewTexture.paperStain.rawValue)
                    .resizable()
                    .interpolation(.high)
                    .opacity(0.55)
            }
            if YearReviewTexture.paperGrain.isAvailable {
                YearReviewTexture.paperGrain.tile
            }
        }
        .blendMode(.multiply)
        .allowsHitTesting(false)
    }
}

/// Watercolor: a flat fill thinned by a mottled mask, with pigment gathered at the edge.
/// It stands in for the mockups' `#wash` and `#land` SVG filters using only fills, a
/// mask, and one small blur, which `ImageRenderer` draws.
struct YearReviewWash<S: Shape>: View {
    var shape: S
    var hex: UInt32
    var fine = false
    /// Width of the darker rim; 0 leaves it out (do that for hundreds of small shapes).
    var edge: CGFloat = 2.5
    var opacity: Double = 1
    var evenOdd = false

    var body: some View {
        ZStack {
            mottled
            if edge > 0 {
                shape
                    .stroke(Color(yearReviewHex: YearReviewPalette.darker(hex, by: 0.2), opacity: 0.55), lineWidth: edge)
                    .blur(radius: 1.2)
            }
        }
        .opacity(opacity)
    }

    private var texture: YearReviewTexture { fine ? .washMottleFine : .washMottle }

    @ViewBuilder private var mottled: some View {
        if texture.isAvailable {
            filled.mask { texture.tile }
        } else {
            filled.opacity(0.85)
        }
    }

    private var filled: some View {
        shape.fill(Color(yearReviewHex: hex), style: FillStyle(eoFill: evenOdd))
    }
}

/// A sheet of card stock with a soft shadow: torn, rough-cut, or square.
struct YearReviewCard: View {
    enum Edge {
        case torn, rough, square
    }

    var edge: Edge = .rough
    var hex: UInt32 = YearReviewPalette.card
    var seed: UInt32 = 2
    var shadowRadius: CGFloat = 14
    var shadowY: CGFloat = 14
    var shadowOpacity: Double = 0.24

    var body: some View {
        sheet.shadow(color: YearReviewPalette.shadowColor(shadowOpacity), radius: shadowRadius, x: 0, y: shadowY)
    }

    @ViewBuilder private var sheet: some View {
        switch edge {
        case .torn:
            TornPaperShape(seed: seed).fill(Color(yearReviewHex: hex))
        case .rough:
            RoughRectangle(seed: seed).fill(Color(yearReviewHex: hex))
        case .square:
            Rectangle().fill(Color(yearReviewHex: hex))
        }
    }
}

/// Ruled notebook lines every `spacing` points, starting `firstLine` from the top.
struct YearReviewRuledLines: Shape {
    var spacing: CGFloat
    var firstLine: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard spacing > 4 else { return path }
        var y = rect.minY + firstLine
        while y < rect.maxY {
            path.addRect(CGRect(x: rect.minX, y: y, width: rect.width, height: 2))
            y += spacing
        }
        return path
    }
}
