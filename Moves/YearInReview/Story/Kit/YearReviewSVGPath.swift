import SwiftUI

/// Reads the subset of SVG path data the mockups use (M L H V C S Q T A Z, absolute and
/// relative, with implicit repeats) so their hand-drawn icons and doodles can be pasted in
/// as strings. Anything it cannot read ends the path where it stands; it never traps.
enum YearReviewSVGPath {
    static func path(_ data: String) -> Path {
        var scanner = Scanner(data)
        var path = Path()
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastCubicControl: CGPoint?
        var lastQuadControl: CGPoint?

        while let command = scanner.command() {
            let relative = command.isLowercase
            let kind = Character(command.uppercased())
            var isFirst = true
            repeat {
                let origin = relative ? current : CGPoint.zero
                switch kind {
                case "M":
                    guard let x = scanner.number(), let y = scanner.number() else { return path }
                    let point = CGPoint(x: origin.x + x, y: origin.y + y)
                    if isFirst {
                        path.move(to: point)
                        subpathStart = point
                    } else {
                        path.addLine(to: point)
                    }
                    current = point
                    lastCubicControl = nil
                    lastQuadControl = nil
                case "L":
                    guard let x = scanner.number(), let y = scanner.number() else { return path }
                    current = CGPoint(x: origin.x + x, y: origin.y + y)
                    path.addLine(to: current)
                    lastCubicControl = nil
                    lastQuadControl = nil
                case "H":
                    guard let x = scanner.number() else { return path }
                    current = CGPoint(x: origin.x + x, y: current.y)
                    path.addLine(to: current)
                    lastCubicControl = nil
                    lastQuadControl = nil
                case "V":
                    guard let y = scanner.number() else { return path }
                    current = CGPoint(x: current.x, y: origin.y + y)
                    path.addLine(to: current)
                    lastCubicControl = nil
                    lastQuadControl = nil
                case "C":
                    guard let x1 = scanner.number(), let y1 = scanner.number(),
                          let x2 = scanner.number(), let y2 = scanner.number(),
                          let x = scanner.number(), let y = scanner.number() else { return path }
                    let control1 = CGPoint(x: origin.x + x1, y: origin.y + y1)
                    let control2 = CGPoint(x: origin.x + x2, y: origin.y + y2)
                    let end = CGPoint(x: origin.x + x, y: origin.y + y)
                    path.addCurve(to: end, control1: control1, control2: control2)
                    current = end
                    lastCubicControl = control2
                    lastQuadControl = nil
                case "S":
                    guard let x2 = scanner.number(), let y2 = scanner.number(),
                          let x = scanner.number(), let y = scanner.number() else { return path }
                    let control1 = reflected(lastCubicControl, around: current)
                    let control2 = CGPoint(x: origin.x + x2, y: origin.y + y2)
                    let end = CGPoint(x: origin.x + x, y: origin.y + y)
                    path.addCurve(to: end, control1: control1, control2: control2)
                    current = end
                    lastCubicControl = control2
                    lastQuadControl = nil
                case "Q":
                    guard let x1 = scanner.number(), let y1 = scanner.number(),
                          let x = scanner.number(), let y = scanner.number() else { return path }
                    let control = CGPoint(x: origin.x + x1, y: origin.y + y1)
                    let end = CGPoint(x: origin.x + x, y: origin.y + y)
                    path.addQuadCurve(to: end, control: control)
                    current = end
                    lastQuadControl = control
                    lastCubicControl = nil
                case "T":
                    guard let x = scanner.number(), let y = scanner.number() else { return path }
                    let control = reflected(lastQuadControl, around: current)
                    let end = CGPoint(x: origin.x + x, y: origin.y + y)
                    path.addQuadCurve(to: end, control: control)
                    current = end
                    lastQuadControl = control
                    lastCubicControl = nil
                case "A":
                    guard let rx = scanner.number(), let ry = scanner.number(),
                          let rotation = scanner.number(),
                          let largeArc = scanner.flag(), let sweep = scanner.flag(),
                          let x = scanner.number(), let y = scanner.number() else { return path }
                    let end = CGPoint(x: origin.x + x, y: origin.y + y)
                    addArc(to: &path, from: current, to: end, rx: rx, ry: ry,
                           rotationDegrees: rotation, largeArc: largeArc, sweep: sweep)
                    current = end
                    lastCubicControl = nil
                    lastQuadControl = nil
                case "Z":
                    path.closeSubpath()
                    current = subpathStart
                    lastCubicControl = nil
                    lastQuadControl = nil
                default:
                    return path
                }
                isFirst = false
            } while kind != "Z" && scanner.hasNumberAhead()
        }
        return path
    }

    private static func reflected(_ control: CGPoint?, around point: CGPoint) -> CGPoint {
        guard let control else { return point }
        return CGPoint(x: 2 * point.x - control.x, y: 2 * point.y - control.y)
    }

    /// SVG's endpoint arc as cubic curves (SVG 1.1 implementation notes, F.6.5).
    private static func addArc(
        to path: inout Path,
        from start: CGPoint,
        to end: CGPoint,
        rx rawRX: CGFloat,
        ry rawRY: CGFloat,
        rotationDegrees: CGFloat,
        largeArc: Bool,
        sweep: Bool
    ) {
        var rx = Double(abs(rawRX))
        var ry = Double(abs(rawRY))
        guard rx > 0, ry > 0, start != end else {
            path.addLine(to: end)
            return
        }
        let phi = Double(rotationDegrees) * Double.pi / 180.0
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)
        let x1 = Double(start.x)
        let y1 = Double(start.y)
        let x2 = Double(end.x)
        let y2 = Double(end.y)
        let halfDX = (x1 - x2) / 2.0
        let halfDY = (y1 - y2) / 2.0
        let x1p = cosPhi * halfDX + sinPhi * halfDY
        let y1p = -sinPhi * halfDX + cosPhi * halfDY

        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1 {
            let grow = lambda.squareRoot()
            rx *= grow
            ry *= grow
        }
        let numerator = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
        let denominator = rx * rx * y1p * y1p + ry * ry * x1p * x1p
        var coefficient = 0.0
        if denominator > 0 {
            coefficient = (max(numerator, 0) / denominator).squareRoot()
        }
        if largeArc == sweep { coefficient = -coefficient }
        let cxp = coefficient * (rx * y1p / ry)
        let cyp = coefficient * -(ry * x1p / rx)
        let cx = cosPhi * cxp - sinPhi * cyp + (x1 + x2) / 2.0
        let cy = sinPhi * cxp + cosPhi * cyp + (y1 + y2) / 2.0

        let startAngle = atan2((y1p - cyp) / ry, (x1p - cxp) / rx)
        let endAngle = atan2((-y1p - cyp) / ry, (-x1p - cxp) / rx)
        var delta = endAngle - startAngle
        if !sweep && delta > 0 { delta -= 2.0 * Double.pi }
        if sweep && delta < 0 { delta += 2.0 * Double.pi }

        let segments = max(Int((abs(delta) / (Double.pi / 2.0)).rounded(.up)), 1)
        let step = delta / Double(segments)
        let handle = 4.0 / 3.0 * tan(step / 4.0)

        func mapped(_ ux: Double, _ uy: Double) -> CGPoint {
            let x = cx + rx * ux * cosPhi - ry * uy * sinPhi
            let y = cy + rx * ux * sinPhi + ry * uy * cosPhi
            return CGPoint(x: x, y: y)
        }

        for index in 0..<segments {
            let a1 = startAngle + Double(index) * step
            let a2 = a1 + step
            let control1 = mapped(cos(a1) - handle * sin(a1), sin(a1) + handle * cos(a1))
            let control2 = mapped(cos(a2) + handle * sin(a2), sin(a2) - handle * cos(a2))
            let point = index == segments - 1 ? end : mapped(cos(a2), sin(a2))
            path.addCurve(to: point, control1: control1, control2: control2)
        }
    }

    private struct Scanner {
        private let characters: [Character]
        private var index = 0

        init(_ text: String) {
            characters = Array(text)
        }

        private func isDigit(_ character: Character) -> Bool {
            character >= "0" && character <= "9"
        }

        private mutating func skipSeparators() {
            while index < characters.count {
                let character = characters[index]
                if character == " " || character == "," || character == "\n" || character == "\t" || character == "\r" {
                    index += 1
                } else {
                    break
                }
            }
        }

        mutating func command() -> Character? {
            skipSeparators()
            guard index < characters.count else { return nil }
            let character = characters[index]
            guard character.isASCII, character.isLetter else { return nil }
            index += 1
            return character
        }

        mutating func hasNumberAhead() -> Bool {
            skipSeparators()
            guard index < characters.count else { return false }
            let character = characters[index]
            return isDigit(character) || character == "." || character == "-" || character == "+"
        }

        mutating func flag() -> Bool? {
            skipSeparators()
            guard index < characters.count else { return nil }
            let character = characters[index]
            guard character == "0" || character == "1" else { return nil }
            index += 1
            return character == "1"
        }

        mutating func number() -> CGFloat? {
            skipSeparators()
            var text = ""
            var sawDigit = false
            var sawDot = false
            if index < characters.count, characters[index] == "-" || characters[index] == "+" {
                text.append(characters[index])
                index += 1
            }
            while index < characters.count {
                let character = characters[index]
                if isDigit(character) {
                    text.append(character)
                    sawDigit = true
                    index += 1
                } else if character == ".", !sawDot {
                    text.append(character)
                    sawDot = true
                    index += 1
                } else if character == "e" || character == "E" {
                    // An exponent only when digits follow; otherwise it is not ours.
                    var lookahead = index + 1
                    if lookahead < characters.count, characters[lookahead] == "-" || characters[lookahead] == "+" {
                        lookahead += 1
                    }
                    guard sawDigit, lookahead < characters.count, isDigit(characters[lookahead]) else { break }
                    while index < lookahead {
                        text.append(characters[index])
                        index += 1
                    }
                    while index < characters.count, isDigit(characters[index]) {
                        text.append(characters[index])
                        index += 1
                    }
                    break
                } else {
                    break
                }
            }
            guard sawDigit, let value = Double(text) else { return nil }
            return CGFloat(value)
        }
    }
}
