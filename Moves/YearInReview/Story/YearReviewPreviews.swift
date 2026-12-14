import SwiftUI

// Previews of every frame with the made-up years in `YearReviewSample.swift`. The maps
// need the bundled borders, which load a moment after a preview appears.

private struct YearReviewFramePreview: View {
    var frame: YearReviewFrame
    var stats: YearReviewStats
    var units: YearReviewUnits = .miles

    @State private var world: YearReviewWorld?

    var body: some View {
        YearReviewFrameCanvas {
            YearReviewFrameView(frame: frame, context: YearReviewStoryContext(stats: stats, units: units, world: world))
        }
        .background(Color.black)
        .task {
            YearReviewFonts.registerIfNeeded()
            world = await YearReviewWorld.load()
        }
    }
}

#Preview("Story") {
    YearReviewStoryView(stats: .sample)
}

#Preview("Story, neon") {
    YearReviewStoryView(stats: .sample, initialStyle: .neon)
}

#Preview("Cover") {
    YearReviewFramePreview(frame: .cover, stats: .sample)
}

#Preview("Countries") {
    YearReviewFramePreview(frame: .countries, stats: .sample)
}

#Preview("Cities") {
    YearReviewFramePreview(frame: .cities, stats: .sample)
}

#Preview("Getting around") {
    YearReviewFramePreview(frame: .gettingAround, stats: .sample)
}

#Preview("Rhythm") {
    YearReviewFramePreview(frame: .rhythm, stats: .sample)
}

#Preview("Neon") {
    YearReviewFramePreview(frame: .neonOverview, stats: .sample)
}

// Edge cases

#Preview("One country: cover") {
    YearReviewFramePreview(frame: .cover, stats: .sampleOneCountry)
}

#Preview("One country: countries") {
    YearReviewFramePreview(frame: .countries, stats: .sampleOneCountry)
}

#Preview("One country: cities") {
    YearReviewFramePreview(frame: .cities, stats: .sampleOneCountry)
}

#Preview("No flights: getting around") {
    YearReviewFramePreview(frame: .gettingAround, stats: .sampleNoFlights)
}

#Preview("No flights: neon") {
    YearReviewFramePreview(frame: .neonOverview, stats: .sampleNoFlights)
}

#Preview("No rhythm") {
    YearReviewFramePreview(frame: .rhythm, stats: .sampleNoRhythm)
}

#Preview("Long names: cover") {
    YearReviewFramePreview(frame: .cover, stats: .sampleLongNames)
}

#Preview("Long names: countries") {
    YearReviewFramePreview(frame: .countries, stats: .sampleLongNames)
}

#Preview("Long names: cities") {
    YearReviewFramePreview(frame: .cities, stats: .sampleLongNames)
}

#Preview("Long names: getting around") {
    YearReviewFramePreview(frame: .gettingAround, stats: .sampleLongNames)
}

#Preview("Kilometers: cover") {
    YearReviewFramePreview(frame: .cover, stats: .sample, units: .kilometers)
}

#Preview("Kilometers: getting around") {
    YearReviewFramePreview(frame: .gettingAround, stats: .sample, units: .kilometers)
}

#Preview("Kilometers: story") {
    YearReviewStoryView(stats: .sample, initialStyle: .scrapbook, units: .kilometers)
}

#Preview("No cities: cover") {
    YearReviewFramePreview(frame: .cover, stats: .sampleNoCities)
}

#Preview("No cities: countries") {
    YearReviewFramePreview(frame: .countries, stats: .sampleNoCities)
}

#Preview("No cities: cities") {
    YearReviewFramePreview(frame: .cities, stats: .sampleNoCities)
}
