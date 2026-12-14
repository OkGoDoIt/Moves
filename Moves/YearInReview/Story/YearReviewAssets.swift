import Photos
import SwiftUI
import UIKit

extension YearReviewUnits {
    /// The units the person picked for the story, or the phone's when they picked none.
    static var current: YearReviewUnits {
        YearReviewUnitsChoice.stored.units
    }

    /// Miles or kilometers as the rest of Moves shows road distances.
    static var phone: YearReviewUnits {
        MovesStatisticsFormatting.roadUnitMeters == 1_000 ? .kilometers : .miles
    }
}

/// Everything a frame draws from: the numbers, and the two things that have to be loaded
/// before a frame can be drawn in one pass (the country outlines and the photos).
///
/// Privacy: a frame shows only what is in `stats`: country, city, and airport names, the
/// counts, and one picture per polaroid city: a well-known photo of the city from Wikipedia,
/// or a photo the person chose themselves. Nothing is taken from the photo library unless
/// the person picked it. No recorded route, sample, or heat map is drawn.
struct YearReviewStoryContext {
    var stats: YearReviewStats
    var units: YearReviewUnits = .current
    var world: YearReviewWorld?
    /// Loaded pictures by city id.
    var photos: [String: UIImage] = [:]

    func photo(for city: YearReviewStats.City) -> UIImage? {
        photos[city.id]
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

    /// One picture per polaroid city, by city id: the photo the person chose for it, else a
    /// well-known photo of the city (`YearReviewCityPhotos`), else none, and the frame paints
    /// one.
    static func loadPhotos(for stats: YearReviewStats, chosen: [String: String] = [:]) async -> [String: UIImage] {
        var photos: [String: UIImage] = [:]
        // A polaroid's picture is about 400 × 290 in the 1080-wide frame; twice that keeps
        // it sharp when the frame is drawn at full size.
        let target = CGSize(width: 880, height: 640)
        for city in photoCities(stats) {
            if let id = chosen[city.id],
               let image = await PhotoThumbnailLoader.image(for: id, targetSize: target, quality: .highQualityFormat) {
                photos[city.id] = image
            } else if let image = await YearReviewCityPhotos.image(for: city, in: stats) {
                photos[city.id] = image
            }
        }
        return photos
    }
}

/// A well-known photo of a city: the lead picture of its English Wikipedia article (the
/// skyline, the old town, the bridge), else the article's first other photo. Only the
/// city's name goes out, and only for the two polaroid cities when the story opens; the
/// picture is kept in Caches, so a city is looked up once.
enum YearReviewCityPhotos {
    private static let endpoint = URL(string: "https://en.wikipedia.org/w/api.php")!
    /// Wikimedia asks every client to name itself; nothing about the person is in it.
    private static let userAgent = "Moves/1.0 (iOS; year in review city photos)"
    private static let width = 1200
    /// A page whose coordinates are farther than this from the city is about somewhere else.
    private static let farthestKm = 120.0
    /// Pictures that are not photos of the place.
    private static let skippedWords = ["flag", "map", "locator", "location", "seal", "coat_of_arms", "coat of arms",
                                       "logo", "emblem", "montage", "collage", "diagram", "chart", "icon", "signature"]

    static func image(for city: YearReviewStats.City, in stats: YearReviewStats) async -> UIImage? {
        let file = cacheFile(for: city.id)
        if let data = try? Data(contentsOf: file), let image = UIImage(data: data) { return image }
        let country = PlacesGeography.countryName(forCountryCode: city.countryCode)
        for title in [city.name, "\(city.name), \(country)"] {
            guard let url = await photoURL(title: title, near: city) else { continue }
            guard let data = await fetch(url), let image = UIImage(data: data) else { continue }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return image
        }
        return nil
    }

    private static func cacheFile(for cityID: String) -> URL {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let safe = cityID.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "-" }.joined()
        return folder.appendingPathComponent("YearReview/CityPhotos/\(safe).jpg")
    }

    /// The picture for the article called `title`, when that article is about this city.
    private static func photoURL(title: String, near city: YearReviewStats.City) async -> URL? {
        let lead = await query([
            "prop": "pageimages|coordinates|pageprops", "piprop": "thumbnail|name", "pithumbsize": String(width),
            "ppprop": "disambiguation", "titles": title,
        ])
        guard let page = (lead?["query"] as? [String: Any])?["pages"] as? [[String: Any]],
              let first = page.first, first["missing"] == nil,
              (first["pageprops"] as? [String: Any])?["disambiguation"] == nil else { return nil }
        if let coordinates = (first["coordinates"] as? [[String: Any]])?.first,
           let latitude = coordinates["lat"] as? Double, let longitude = coordinates["lon"] as? Double,
           kilometers(latitude, longitude, city.latitude, city.longitude) > farthestKm {
            return nil
        }
        if let name = first["pageimage"] as? String, isPhoto(name),
           let source = (first["thumbnail"] as? [String: Any])?["source"] as? String {
            return URL(string: source)
        }
        // The lead picture is a map or a flag: the article's first photo instead.
        guard let resolved = first["title"] as? String else { return nil }
        let images = await query([
            "generator": "images", "gimlimit": "30", "prop": "imageinfo", "iiprop": "url|mime",
            "iiurlwidth": String(width), "titles": resolved,
        ])
        let pages = (images?["query"] as? [String: Any])?["pages"] as? [[String: Any]] ?? []
        for page in pages {
            guard let name = page["title"] as? String, isPhoto(name),
                  let info = (page["imageinfo"] as? [[String: Any]])?.first,
                  (info["mime"] as? String) == "image/jpeg",
                  let source = info["thumburl"] as? String else { continue }
            return URL(string: source)
        }
        return nil
    }

    private static func isPhoto(_ name: String) -> Bool {
        let lower = name.lowercased()
        guard lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") else { return false }
        return !skippedWords.contains { lower.contains($0) }
    }

    private static func query(_ parameters: [String: String]) async -> [String: Any]? {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        var items = [
            URLQueryItem(name: "action", value: "query"), URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"), URLQueryItem(name: "redirects", value: "1"),
        ]
        items += parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        components?.queryItems = items
        guard let url = components?.url, let data = await fetch(url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func fetch(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    private static func kilometers(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let radians = Double.pi / 180
        let dLat = (lat2 - lat1) * radians
        let dLon = (lon2 - lon1) * radians
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * radians) * cos(lat2 * radians) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371 * asin(min(1, a.squareRoot()))
    }
}
