import Photos
import SwiftUI
import UIKit
import Vision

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

    /// One photo per polaroid city: the best-looking of the photos taken there, as Vision's
    /// aesthetics score judges them on the phone, never a receipt, a screenshot, or a
    /// document. Read-only, through the same loader the timeline's thumbnails use.
    static func loadPhotos(for stats: YearReviewStats) async -> [String: UIImage] {
        var photos: [String: UIImage] = [:]
        // A polaroid's picture is about 400 × 290 in the 1080-wide frame; twice that keeps
        // it sharp when the frame is drawn at full size.
        let target = CGSize(width: 880, height: 640)
        var used: Set<String> = []
        for city in photoCities(stats) {
            let ranked = await YearReviewPhotoPicker.ranked(city.photoAssetIDs.filter { !used.contains($0) })
            for id in ranked {
                if let image = await PhotoThumbnailLoader.image(for: id, targetSize: target, quality: .highQualityFormat) {
                    photos[id] = image
                    used.insert(id)
                    break
                }
            }
        }
        return photos
    }
}

/// Puts a city's photos in the order a polaroid wants them: Vision's aesthetics score on a
/// small copy of each, a favorite above the rest, a landscape picture above a portrait one
/// (the polaroids are wider than tall), and anything Vision calls a utility shot (receipts,
/// screenshots, documents, whiteboards) last of all.
enum YearReviewPhotoPicker {
    /// How many of a city's photos are looked at; the data layer offers them spread over
    /// the time spent there.
    static let candidates = 36

    static func ranked(_ ids: [String]) async -> [String] {
        guard !ids.isEmpty else { return [] }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return ids }
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: Array(ids.prefix(candidates)), options: nil)
        var assets: [String: PHAsset] = [:]
        fetched.enumerateObjects { asset, _, _ in assets[asset.localIdentifier] = asset }

        var scored: [(id: String, score: Double)] = []
        for id in ids.prefix(candidates) {
            guard let asset = assets[id], asset.mediaType == .image,
                  !asset.mediaSubtypes.contains(.photoScreenshot) else { continue }
            var score = 0.0
            if let look = await aesthetics(of: id) {
                if look.isUtility { continue }
                score += look.overall
            }
            if asset.isFavorite { score += 0.6 }
            if asset.pixelWidth > asset.pixelHeight { score += 0.25 }
            scored.append((id, score))
        }
        let best = scored.sorted { $0.score > $1.score }.map(\.id)
        // Anything not judged keeps its place behind the judged ones.
        return best + ids.filter { !best.contains($0) }
    }

    /// Vision's view of a small copy: how good it looks (-1...1), and whether it is a
    /// picture of a thing rather than a moment.
    private static func aesthetics(of id: String) async -> (overall: Double, isUtility: Bool)? {
        guard let image = await PhotoThumbnailLoader.image(for: id, targetSize: CGSize(width: 360, height: 360),
                                                           quality: .highQualityFormat),
              let cgImage = image.cgImage else { return nil }
        do {
            let observation = try await CalculateImageAestheticsScoresRequest().perform(on: cgImage)
            return (Double(observation.overallScore), observation.isUtility)
        } catch {
            return nil
        }
    }
}
