import Photos
import SwiftUI
import UIKit

extension YearReviewUnits {
    /// Miles or kilometers as the rest of Moves shows road distances.
    static var current: YearReviewUnits {
        MovesStatisticsFormatting.roadUnitMeters == 1_000 ? .kilometers : .miles
    }
}

/// Everything a frame draws from: the numbers, and the two things that have to be loaded
/// before a frame can be drawn in one pass (the country outlines and the photos).
///
/// Privacy: a frame shows only what is in `stats`: country, city, and airport names, the
/// counts, and photos whose ids `stats` lists (already filtered against privacy zones by
/// the data layer). No recorded route, sample, or heat map is drawn in this version; the
/// lines on the maps are straight arcs between flight endpoints.
struct YearReviewStoryContext {
    var stats: YearReviewStats
    var units: YearReviewUnits = .current
    var world: YearReviewWorld?
    /// Loaded photos by `PHAsset` local identifier.
    var photos: [String: UIImage] = [:]

    /// The best photo that loaded for a city.
    func photo(for city: YearReviewStats.City) -> UIImage? {
        for id in city.photoAssetIDs {
            if let image = photos[id] { return image }
        }
        return nil
    }

    func countryHex(_ code: String) -> UInt32 {
        YearReviewPalette.countryColor(for: code, in: stats)
    }
}

@MainActor
enum YearReviewAssets {
    /// The cities whose photos the frames use: the cover's two polaroids.
    static func photoCities(_ stats: YearReviewStats) -> [YearReviewStats.City] {
        Array(stats.storyCities.prefix(2))
    }

    /// One photo per polaroid city: the first of its ids that the library still has.
    /// Read-only, through the same loader the timeline's thumbnails use.
    static func loadPhotos(for stats: YearReviewStats) async -> [String: UIImage] {
        var photos: [String: UIImage] = [:]
        // A polaroid's picture is about 400 × 290 in the 1080-wide frame; twice that keeps
        // it sharp when the frame is drawn at full size.
        let target = CGSize(width: 880, height: 640)
        for city in photoCities(stats) {
            for id in city.photoAssetIDs {
                if let image = await PhotoThumbnailLoader.image(for: id, targetSize: target, quality: .highQualityFormat) {
                    photos[id] = image
                    break
                }
            }
        }
        return photos
    }
}
