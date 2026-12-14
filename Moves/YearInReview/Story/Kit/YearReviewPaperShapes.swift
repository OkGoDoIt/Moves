import SwiftUI

extension Path {
    /// The path as straight pieces no longer than `step`, one array per subpath.
    func yearReviewFlattened(step: CGFloat) -> [(points: [CGPoint], closed: Bool)] {
        var result: [(points: [CGPoint], closed: Bool)] = []
        var points: [CGPoint] = []
        var start = CGPoint.zero
        var current = CGPoint.zero
        let safeStep = max(step, 0.5)

        func pieces(_ length: CGFloat) -> Int {
            min(max(Int((length / safeStep).rounded(.up)), 1), 400)
        }

        func finish(closed: Bool) {
            if points.count > 1 {
                result.append((points: points, closed: closed))
            }
            points = []
        }

        forEach { element in
            switch element {
            case .move(let to):
                finish(closed: false)
                points = [to]
                start = to
                current = to
            case .line(let to):
                let count = pieces(hypot(to.x - current.x, to.y - current.y))
                for index in 1...count {
                    let t = CGFloat(index) / CGFloat(count)
                    points.append(CGPoint(x: current.x + (to.x - current.x) * t, y: current.y + (to.y - current.y) * t))
                }
                current = to
            case .quadCurve(let to, let control):
                let length = hypot(control.x - current.x, control.y - current.y) + hypot(to.x - control.x, to.y - control.y)
                let count = pieces(length)
                for index in 1...count {
                    let t = CGFloat(index) / CGFloat(count)
                    let u = 1 - t
                    let x = u * u * current.x + 2 * u * t * control.x + t * t * to.x
                    let y = u * u * current.y + 2 * u * t * control.y + t * t * to.y
                    points.append(CGPoint(x: x, y: y))
                }
                current = to
            case .curve(let to, let control1, let control2):
                let length = hypot(control1.x - current.x, control1.y - current.y)
                    + hypot(control2.x - control1.x, control2.y - control1.y)
                    + hypot(to.x - control2.x, to.y - control2.y)
                let count = pieces(length)
                for index in 1...count {
                    let t = CGFloat(index) / CGFloat(count)
                    let u = 1 - t
                    let a = u * u * u
                    let b = 3 * u * u * t
                    let c = 3 * u * t * t
                    let d = t * t * t
                    let x = a * current.x + b * control1.x + c * control2.x + d * to.x
                    let y = a * current.y + b * control1.y + c * control2.y + d * to.y
                    points.append(CGPoint(x: x, y: y))
                }
                current = to
            case .closeSubpath:
                if points.count > 1 {
                    let count = pieces(hypot(start.x - current.x, start.y - current.y))
                    if count > 1 {
                        for index in 1..<count {
                            let t = CGFloat(index) / CGFloat(count)
                            points.append(CGPoint(x: current.x + (start.x - current.x) * t, y: current.y + (start.y - current.y) * t))
                        }
                    }
                }
                finish(closed: true)
                points = [start]
                current = start
            }
        }
        finish(closed: false)
        return result
    }

    /// The hand-drawn wobble: every point pushed by smooth noise, as the mockups' SVG
    /// displacement filters did. `frequency` and `amplitude` follow those filters
    /// (`#rough2` is 0.06 and 1.5, `#rough` 0.035 and 2.5, `#torn` 0.09 and 6).
    func yearReviewRough(frequency: Double = 0.06, amplitude: Double = 1.5, seed: UInt32 = 9, step: CGFloat = 6) -> Path {
        var rough = Path()
        for subpath in yearReviewFlattened(step: step) {
            var moved: [CGPoint] = []
            moved.reserveCapacity(subpath.points.count)
            for point in subpath.points {
                let push = YearReviewNoise.displacement(at: point, frequency: frequency, amplitude: amplitude, seed: seed)
                moved.append(CGPoint(x: point.x + push.width, y: point.y + push.height))
            }
            rough.addLines(moved)
            if subpath.closed { rough.closeSubpath() }
        }
        return rough
    }
}

/// A rectangle whose edges wobble a little, like a card cut with scissors.
struct RoughRectangle: Shape {
    var cornerRadius: CGFloat = 0
    var seed: UInt32 = 9
    var frequency: Double = 0.06
    var amplitude: Double = 1.5

    func path(in rect: CGRect) -> Path {
        let base = cornerRadius > 0
            ? Path(roundedRect: rect, cornerRadius: cornerRadius)
            : Path(rect)
        return base.yearReviewRough(frequency: frequency, amplitude: amplitude, seed: seed, step: 8)
    }
}

/// A sheet torn out of a pad: the mockups' `#torn` filter.
struct TornPaperShape: Shape {
    var seed: UInt32 = 2
    var amplitude: Double = 6

    func path(in rect: CGRect) -> Path {
        Path(rect).yearReviewRough(frequency: 0.09, amplitude: amplitude, seed: seed, step: 5)
    }
}

/// Washi tape with pinked long edges, from the mockups' clip polygon.
struct TapeShape: Shape {
    private static let top: [(CGFloat, CGFloat)] = [
        (0, 8), (4, 0), (9, 10), (14, 2), (20, 9), (27, 0), (34, 8), (41, 1), (48, 9), (55, 0),
        (62, 7), (69, 1), (76, 9), (83, 0), (90, 8), (96, 1), (100, 9)
    ]
    private static let bottom: [(CGFloat, CGFloat)] = [
        (100, 92), (96, 100), (90, 91), (83, 100), (76, 92), (69, 100), (62, 92), (55, 100), (48, 91),
        (41, 100), (34, 92), (27, 100), (20, 91), (14, 100), (9, 92), (4, 100), (0, 91)
    ]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let all = Self.top + Self.bottom
        for (index, corner) in all.enumerated() {
            let point = CGPoint(
                x: rect.minX + rect.width * corner.0 / 100,
                y: rect.minY + rect.height * corner.1 / 100
            )
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}

/// A strip of tape in one of the mockups' four tints.
struct YearReviewTape: View {
    enum Tint {
        case kraft, pink, blue, mint, yellow

        var color: Color {
            switch self {
            case .kraft: return Color(.sRGB, red: 236 / 255, green: 214 / 255, blue: 150 / 255, opacity: 0.78)
            case .pink: return Color(.sRGB, red: 240 / 255, green: 170 / 255, blue: 170 / 255, opacity: 0.72)
            case .blue: return Color(.sRGB, red: 160 / 255, green: 196 / 255, blue: 226 / 255, opacity: 0.75)
            case .mint: return Color(.sRGB, red: 170 / 255, green: 214 / 255, blue: 186 / 255, opacity: 0.75)
            case .yellow: return Color(.sRGB, red: 247 / 255, green: 208 / 255, blue: 74 / 255, opacity: 0.92)
            }
        }
    }

    var tint: Tint = .kraft
    var width: CGFloat
    var height: CGFloat = 50

    var body: some View {
        TapeShape()
            .fill(tint.color)
            .frame(width: width, height: height)
            .shadow(color: Color.black.opacity(0.08), radius: 1, x: 0, y: 1)
    }
}

/// A highlighter swipe: the mockups' `brush()` with the same generator, so a seed gives
/// the stroke it gave there.
struct BrushStroke: Shape {
    var seed: Int = 1

    func path(in rect: CGRect) -> Path {
        let w = Double(rect.width)
        let h = Double(rect.height)
        guard w > 12, h > 4 else { return Path(rect) }
        var random = YearReviewLCG(seed: seed)
        var points: [CGPoint] = []
        points.append(CGPoint(x: 6, y: h * 0.28 + random.next(6)))
        let steps = 10
        for index in 1...steps {
            let x = w / Double(steps) * Double(index) - random.next(8)
            let y = h * 0.18 + random.next(h * 0.16)
            points.append(CGPoint(x: x, y: y))
        }
        points.append(CGPoint(x: w - 2, y: h * 0.5))
        for index in stride(from: steps, through: 0, by: -1) {
            let x = w / Double(steps) * Double(index) + random.next(8)
            let y = h * 0.72 + random.next(h * 0.18)
            points.append(CGPoint(x: x, y: y))
        }
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        let rough = path.yearReviewRough(frequency: 0.035, amplitude: 2.5, seed: UInt32(truncatingIfNeeded: seed) &+ 4, step: 10)
        return rough.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// A ruled line drawn by hand.
struct YearReviewRoughLine: Shape {
    var seed: UInt32 = 9

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path.yearReviewRough(frequency: 0.06, amplitude: 1.5, seed: seed, step: 8)
    }
}

/// Any SVG path string as a shape in its own view box, scaled to the frame it is given.
struct YearReviewSVGShape: Shape {
    var data: String
    var viewBox: CGSize
    /// Wobble in view-box units; 0 leaves the path as written.
    var roughness: Double = 1.5
    var seed: UInt32 = 9

    func path(in rect: CGRect) -> Path {
        var path = YearReviewSVGPath.path(data)
        if roughness > 0 {
            path = path.yearReviewRough(frequency: 0.06, amplitude: roughness, seed: seed, step: 5)
        }
        guard viewBox.width > 0, viewBox.height > 0 else { return path }
        let transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / viewBox.width, y: rect.height / viewBox.height)
        return path.applying(transform)
    }
}

/// A heart, drawn rather than typed: none of the bundled faces has one.
struct YearReviewHeart: Shape {
    func path(in rect: CGRect) -> Path {
        let data = "M32 54 C 10 38, 4 26, 10 16 C 16 6, 28 8, 32 20 C 36 8, 48 6, 54 16 C 60 26, 54 38, 32 54 Z"
        return YearReviewSVGShape(data: data, viewBox: CGSize(width: 64, height: 64), roughness: 1.0, seed: 5).path(in: rect)
    }
}
