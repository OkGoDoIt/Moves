import SwiftUI

/// The two looks of the story.
enum YearReviewStyle: String, CaseIterable, Identifiable, Sendable {
    case scrapbook
    case neon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scrapbook: return YearReviewCopyKey.storyStyleScrapbook.text()
        case .neon: return YearReviewCopyKey.storyStyleNeon.text()
        }
    }
}

/// One picture of the story.
enum YearReviewFrame: String, CaseIterable, Identifiable, Sendable {
    case cover
    case countries
    case cities
    case gettingAround
    case onFoot
    case rhythm
    case neonOverview
    case neonCountries
    case neonCities
    case neonGettingAround
    case neonOnFoot
    case neonRhythm

    var id: String { rawValue }

    /// The two looks tell the same story, chapter for chapter.
    static func frames(for style: YearReviewStyle) -> [YearReviewFrame] {
        switch style {
        case .scrapbook: return [.cover, .countries, .cities, .gettingAround, .onFoot, .rhythm]
        case .neon: return [.neonOverview, .neonCountries, .neonCities, .neonGettingAround, .neonOnFoot, .neonRhythm]
        }
    }
}

/// A frame at its true size, 1080 × 1920. This is what `ImageRenderer` draws and what
/// `YearReviewFrameCanvas` scales down for the screen, so the two cannot differ.
struct YearReviewFrameView: View {
    var frame: YearReviewFrame
    var context: YearReviewStoryContext

    var body: some View {
        content
            .frame(width: YearReviewCanvasSize.width, height: YearReviewCanvasSize.height)
            .clipped()
            // A frame is a picture: it does not follow the phone's appearance, text size,
            // or writing direction.
            .environment(\.colorScheme, .light)
            .environment(\.layoutDirection, .leftToRight)
            .environment(\.dynamicTypeSize, .large)
    }

    @ViewBuilder private var content: some View {
        switch frame {
        case .cover:
            YearReviewCoverFrame(context: context)
        case .countries:
            YearReviewCountriesFrame(context: context)
        case .cities:
            YearReviewCitiesFrame(context: context)
        case .gettingAround:
            YearReviewGettingAroundFrame(context: context)
        case .onFoot:
            YearReviewOnFootFrame(context: context)
        case .rhythm:
            YearReviewRhythmFrame(context: context)
        case .neonOverview:
            YearReviewNeonOverviewFrame(context: context)
        case .neonCountries:
            YearReviewNeonCountriesFrame(context: context)
        case .neonCities:
            YearReviewNeonCitiesFrame(context: context)
        case .neonGettingAround:
            YearReviewNeonGettingAroundFrame(context: context)
        case .neonOnFoot:
            YearReviewNeonOnFootFrame(context: context)
        case .neonRhythm:
            YearReviewNeonRhythmFrame(context: context)
        }
    }
}

/// Lays its content out at 1080 × 1920 and scales it to fit whatever space it is given.
struct YearReviewFrameCanvas<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / YearReviewCanvasSize.width, proxy.size.height / YearReviewCanvasSize.height)
            content()
                .frame(width: YearReviewCanvasSize.width, height: YearReviewCanvasSize.height)
                .scaleEffect(scale, anchor: .center)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(YearReviewCanvasSize.width / YearReviewCanvasSize.height, contentMode: .fit)
    }
}

/// A scrapbook page: paper, the page's pieces, then stains and grain over all of it.
struct YearReviewScrapbookPage<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            YearReviewPaperBackground()
                .frame(width: YearReviewCanvasSize.width, height: YearReviewCanvasSize.height)
            content()
            YearReviewPaperGrain()
                .frame(width: YearReviewCanvasSize.width, height: YearReviewCanvasSize.height)
        }
        .frame(width: YearReviewCanvasSize.width, height: YearReviewCanvasSize.height, alignment: .topLeading)
    }
}

/// The taped "Chapter 02" label and the two-line marker title most pages open with.
struct YearReviewChapterHeader: View {
    var number: Int
    var tint: YearReviewTape.Tint
    var line1: String
    var line2: String
    var titleSize: CGFloat
    var titleTop: CGFloat = 170
    var titleRotation: Double = -2.5
    var tapeRotation: Double = -3
    var labelTop: CGFloat = 92
    /// The highlighter swipe under the second line: x, y, width, height, seed.
    var brush: (x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, seed: Int)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let brush {
                BrushStroke(seed: brush.seed)
                    .fill(Color(yearReviewHex: YearReviewPalette.highlighter, opacity: 0.7))
                    .frame(width: brush.width, height: brush.height)
                    .at(brush.x, brush.y, rotate: titleRotation)
            }
            YearReviewTape(tint: tint, width: 270, height: 66)
                .at(70, labelTop, rotate: tapeRotation)
            YearReviewLine.caps(YearReviewCopyKey.chapter.text(["number": String(format: "%02d", number)]), 40, tracking: 3)
                .frame(height: 50)
                .at(96, labelTop + 8, rotate: tapeRotation)
            VStack(alignment: .leading, spacing: 0) {
                YearReviewLine.marker(line1, titleSize, lineHeight: 0.95, width: 940)
                YearReviewLine.marker(line2, titleSize, lineHeight: 0.95, width: 940)
            }
            .at(60, titleTop, rotate: titleRotation)
        }
    }
}
