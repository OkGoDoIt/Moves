import SwiftUI

/// One hand-drawn icon, stroked with a round pen.
struct YearReviewIcon: View {
    var name: YearReviewIconName
    var size: CGFloat = 64
    var hex: UInt32 = YearReviewPalette.ink
    /// Pen width in the 64-unit view box, as in the mockups (3.6).
    var lineWidth: CGFloat = 3.6

    var body: some View {
        YearReviewSVGShape(data: name.pathData, viewBox: CGSize(width: 64, height: 64), roughness: 0.9,
                           seed: UInt32(truncatingIfNeeded: name.rawValue.count) &+ 9)
            .stroke(Color(yearReviewHex: hex),
                    style: StrokeStyle(lineWidth: lineWidth * size / 64, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}

/// The icon for a way of travel: drawn by hand when there is one, else the mode's symbol.
struct YearReviewModeIcon: View {
    var modeID: String
    var symbol: String
    var size: CGFloat = 64
    var hex: UInt32 = YearReviewPalette.ink

    var body: some View {
        if let name = YearReviewIconName(modeID: modeID) {
            YearReviewIcon(name: name, size: size, hex: hex, lineWidth: 4)
        } else {
            Image(systemName: symbol.isEmpty ? "point.topleft.down.to.point.bottomright.curvepath" : symbol)
                .font(.system(size: size * 0.62, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(yearReviewHex: hex))
                .frame(width: size, height: size)
        }
    }
}

/// Small drawings in several pens: the pho bowl and the bridge from the mockups, and a
/// suitcase for a place that has neither.
struct YearReviewDoodle: View {
    struct Stroke {
        var data: String
        var stroke: UInt32?
        var width: CGFloat = 5
        var fill: UInt32?
        var dash: [CGFloat] = []
    }

    enum Kind {
        case pho, bridge, suitcase, loopingPlane

        var viewBox: CGSize {
            switch self {
            case .pho: return CGSize(width: 200, height: 200)
            case .bridge: return CGSize(width: 360, height: 200)
            case .suitcase: return CGSize(width: 200, height: 200)
            case .loopingPlane: return CGSize(width: 300, height: 200)
            }
        }
    }

    var kind: Kind
    /// Width in points; the height follows the drawing's own proportions.
    var width: CGFloat
    var ink: UInt32?

    var body: some View {
        let strokes = Self.strokes(for: kind, ink: ink)
        let box = kind.viewBox
        let scale = width / box.width
        return ZStack {
            ForEach(strokes.indices, id: \.self) { index in
                layer(strokes[index], box: box, scale: scale, seed: UInt32(index) &+ 9)
            }
        }
        .frame(width: width, height: box.height * scale)
    }

    @ViewBuilder
    private func layer(_ stroke: Stroke, box: CGSize, scale: CGFloat, seed: UInt32) -> some View {
        let shape = YearReviewSVGShape(data: stroke.data, viewBox: box, roughness: 1.5, seed: seed)
        if let fill = stroke.fill {
            shape.fill(Color(yearReviewHex: fill))
        }
        if let hex = stroke.stroke {
            shape.stroke(
                Color(yearReviewHex: hex),
                style: StrokeStyle(lineWidth: stroke.width * scale, lineCap: .round, lineJoin: .round,
                                   dash: stroke.dash.map { $0 * scale })
            )
        }
    }

    private static func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> String {
        "M\(cx - rx) \(cy) a\(rx) \(ry) 0 1 0 \(2 * rx) 0 a\(rx) \(ry) 0 1 0 \(-2 * rx) 0 Z "
    }

    static func strokes(for kind: Kind, ink: UInt32?) -> [Stroke] {
        switch kind {
        case .pho:
            let pen = ink ?? YearReviewPalette.ink
            return [
                Stroke(data: "M30 34 L150 112 M52 22 L162 104", stroke: 0x8A5A2B, width: 7),
                Stroke(data: "M70 60c-8-12 8-18 0-30M100 56c-8-12 8-18 0-30M130 60c-8-12 8-18 0-30", stroke: 0x9AA3AD, width: 4),
                Stroke(data: ellipse(100, 100, 82, 20), stroke: pen, width: 5, fill: YearReviewPalette.card),
                Stroke(data: "M38 102c20 10 50 6 70-2s40-6 54 2", stroke: 0xE2B24A, width: 6),
                Stroke(data: "M48 96c18 6 38 2 52-2M110 94c14-4 30-2 40 4", stroke: 0xE2B24A, width: 5),
                Stroke(data: ellipse(74, 96, 7, 7) + ellipse(128, 98, 6, 6), stroke: nil, fill: 0x7FB069),
                Stroke(data: "M92 92l10 6M98 90l4 8", stroke: 0x3E8A4F, width: 4),
                Stroke(data: ellipse(146, 96, 9, 5), stroke: nil, fill: 0xD9573F),
                Stroke(data: "M18 100c0 46 36 74 82 74s82-28 82-74", stroke: pen, width: 5, fill: YearReviewPalette.paper),
                Stroke(data: "M40 132c20 6 40 8 60 8s40-2 60-8", stroke: 0x2F6FB7, width: 4),
                Stroke(data: "M60 152c12 4 26 6 40 6s28-2 40-6", stroke: 0x2F6FB7, width: 3, dash: [6, 8]),
                Stroke(data: "M72 174h56l-6 14H78z", stroke: pen, width: 5, fill: YearReviewPalette.card)
            ]
        case .bridge:
            let pen = ink ?? 0xC8462F
            return [
                Stroke(data: "M10 150 H350", stroke: pen, width: 6),
                Stroke(data: "M100 30 V176 M120 30 V176 M100 30 H120 M100 60 H120 M100 96 H120 M100 128 H120", stroke: pen, width: 6),
                Stroke(data: "M240 30 V176 M260 30 V176 M240 30 H260 M240 60 H260 M240 96 H260 M240 128 H260", stroke: pen, width: 6),
                Stroke(data: "M0 140 C 50 130, 90 60, 110 32 C 140 120, 220 120, 250 32 C 270 70, 310 130, 360 140", stroke: pen, width: 5),
                Stroke(data: "M30 150v-12M50 150v-18M70 150v-34M140 150v-50M160 150v-36M180 150v-30M200 150v-34M220 150v-50M290 150v-34M310 150v-18M330 150v-12", stroke: pen, width: 2.5),
                Stroke(data: "M20 182 q15 -8 30 0 t30 0 M150 188 q15 -8 30 0 t30 0 M280 182 q15 -8 30 0 t30 0", stroke: 0x2F6FB7, width: 3.5),
                Stroke(data: "M150 14 q16 -12 32 -2 q14 -10 30 2", stroke: 0x9AA3AD, width: 3.5)
            ]
        case .suitcase:
            let pen = ink ?? YearReviewPalette.ink
            return [
                Stroke(data: "M76 58 V40 q0 -10 10 -10 h28 q10 0 10 10 V58", stroke: pen, width: 6),
                Stroke(data: "M30 58 h140 q10 0 10 10 v92 q0 10 -10 10 h-140 q-10 0 -10 -10 v-92 q0 -10 10 -10 z",
                       stroke: pen, width: 5, fill: 0xE8A33D),
                Stroke(data: "M58 58 v112 M142 58 v112", stroke: 0x8A5A2B, width: 7),
                Stroke(data: "M84 96 h34 v26 h-34 z", stroke: pen, width: 3, fill: YearReviewPalette.card),
                Stroke(data: "M92 106 h18 M92 114 h12", stroke: 0xC8342A, width: 3),
                Stroke(data: "M44 174 v8 M156 174 v8", stroke: pen, width: 7)
            ]
        case .loopingPlane:
            let pen = ink ?? YearReviewPalette.ink
            return [
                Stroke(data: "M10 170 C 80 160, 120 120, 140 80 C 160 30, 230 30, 220 90 C 212 140, 150 120, 170 80 C 190 40, 260 40, 290 20",
                       stroke: pen, width: 3.5, dash: [9, 9])
            ]
        }
    }
}

/// Filled silhouettes used as rubber-stamp art.
enum YearReviewSilhouette {
    /// The cover's little airliner, nose toward +x, centered on the origin (about 33 × 28).
    static let airliner = "M14 0 L4 -3 L0 -14 L-4 -14 L-2 -3 L-12 -2 L-16 -8 L-19 -8 L-18 0 L-19 8 L-16 8 L-12 2 L-2 3 L-4 14 L0 14 L4 3 Z"

    /// The airliner turned to `degrees` and scaled, centered in the rect it is given.
    struct Airliner: Shape {
        var degrees: Double = 0

        func path(in rect: CGRect) -> Path {
            let base = YearReviewSVGPath.path(YearReviewSilhouette.airliner)
            let scale = min(rect.width / 34, rect.height / 34)
            let transform = CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .rotated(by: CGFloat(degrees * Double.pi / 180))
                .scaledBy(x: scale, y: scale)
            return base.applying(transform)
        }
    }
}
