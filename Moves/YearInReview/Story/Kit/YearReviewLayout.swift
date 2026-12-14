import SwiftUI

/// The frames are laid out like the mockups: every piece at a left/top position in a
/// fixed 1080 × 1920 space, turned about its own center.
enum YearReviewCanvasSize {
    static let width: CGFloat = 1080
    static let height: CGFloat = 1920
    static let size = CGSize(width: width, height: height)
}

/// A fixed-size board whose children are placed from its top-left corner with `at(_:_:)`.
struct YearReviewBoard<Content: View>: View {
    var width: CGFloat
    var height: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: height)
            content()
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }
}

extension View {
    /// CSS `left`/`top` with `transform: rotate()` about the element's center.
    func at(_ x: CGFloat, _ y: CGFloat, rotate degrees: Double = 0) -> some View {
        rotationEffect(.degrees(degrees)).offset(x: x, y: y)
    }
}

/// One line of text in a line box of a known height, so text sits where the mockups put
/// it whatever the face's own ascent and descent are. `width` makes it shrink to fit.
struct YearReviewLine: View {
    var text: String
    var font: Font
    var color: Color
    /// Height of the line box in points.
    var lineHeight: CGFloat?
    /// When set, the text is fitted into this width by shrinking, never wrapped.
    var width: CGFloat?
    var alignment: Alignment = .leading
    var tracking: CGFloat = 0
    var minimumScale: CGFloat = 0.4

    var body: some View {
        if let width {
            // Fit to the width only. The line box is usually shorter than the face's own
            // ascent plus descent (as in CSS), and fitting to it would shrink every line.
            label
                .minimumScaleFactor(minimumScale)
                .frame(width: width, alignment: alignment)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width, height: lineHeight, alignment: alignment)
        } else {
            label
                .fixedSize()
                .frame(height: lineHeight, alignment: alignment)
        }
    }

    private var label: some View {
        Text(text)
            .font(font)
            .tracking(tracking)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

extension YearReviewLine {
    static func marker(_ text: String, _ size: CGFloat, color: Color = YearReviewPalette.inkColor,
                       lineHeight: CGFloat = 0.95, width: CGFloat? = nil, alignment: Alignment = .leading) -> YearReviewLine {
        YearReviewLine(text: text, font: YearReviewFont.marker(size), color: color,
                       lineHeight: size * lineHeight, width: width, alignment: alignment)
    }

    static func hand(_ text: String, _ size: CGFloat, color: Color = YearReviewPalette.inkColor,
                     lineHeight: CGFloat = 1.0, width: CGFloat? = nil, alignment: Alignment = .leading) -> YearReviewLine {
        YearReviewLine(text: text, font: YearReviewFont.hand(size), color: color,
                       lineHeight: size * lineHeight, width: width, alignment: alignment)
    }

    static func number(_ text: String, _ size: CGFloat, color: Color = YearReviewPalette.inkColor,
                       width: CGFloat? = nil, alignment: Alignment = .leading) -> YearReviewLine {
        YearReviewLine(text: text, font: YearReviewFont.number(size), color: color,
                       lineHeight: size * 0.9, width: width, alignment: alignment, tracking: -1)
    }

    static func caps(_ text: String, _ size: CGFloat, color: Color = YearReviewPalette.inkColor,
                     tracking: CGFloat = 1, width: CGFloat? = nil, alignment: Alignment = .leading) -> YearReviewLine {
        YearReviewLine(text: text.uppercased(), font: YearReviewFont.caps(size), color: color,
                       lineHeight: size * 1.1, width: width, alignment: alignment, tracking: tracking)
    }
}

/// A number with its unit set smaller beside it ("3,381 mi"), on one baseline.
struct YearReviewNumberWithUnit: View {
    var number: String
    var unit: String
    var size: CGFloat
    var unitSize: CGFloat
    var color: Color = YearReviewPalette.inkColor
    var width: CGFloat?
    var alignment: Alignment = .leading

    var body: some View {
        if let width {
            row
                .minimumScaleFactor(0.4)
                .frame(width: width, alignment: alignment)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width, height: size * 0.9, alignment: alignment)
        } else {
            row
                .fixedSize()
                .frame(height: size * 0.9, alignment: alignment)
        }
    }

    private var row: some View {
        let figure = Text(number).font(YearReviewFont.number(size)).tracking(-1)
        let suffix = Text(unit.isEmpty ? "" : " " + unit).font(YearReviewFont.number(unitSize))
        return Text("\(figure)\(suffix)")
            .foregroundStyle(color)
            .lineLimit(1)
    }
}
