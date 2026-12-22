import Foundation
import Photos
import UIKit

/// Pictures and traits for photos on screen.
///
/// It has a queue of its own, apart from `PhotoLibraryService`, whose looks through months
/// of the library would otherwise hold up the tiles the person is waiting for.
actor PhotoStills {
    static let shared = PhotoStills()

    private nonisolated let queue = DispatchSerialQueue(label: "Moves.PhotoStills", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let assets: NSCache<NSString, PHAsset> = {
        let cache = NSCache<NSString, PHAsset>()
        cache.countLimit = 2_000
        return cache
    }()

    /// `items` still in the library, with their shapes and whether each is a favorite.
    func resolved(_ items: [PhotoItem]) -> [PhotoItem] {
        // Fetching without access would raise the system prompt from a passing thumbnail.
        guard PhotoLibraryService.shared.hasReadAccess, !items.isEmpty else { return [] }
        var found: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: items.map(\.id), options: nil).enumerateObjects { asset, _, _ in
            found[asset.localIdentifier] = asset
        }
        return items.compactMap { item in
            guard let asset = found[item.id] else { return nil }
            assets.setObject(asset, forKey: item.id as NSString)
            var item = item
            item.isFavorite = asset.isFavorite
            if asset.pixelWidth > 0, asset.pixelHeight > 0 {
                item.aspect = Double(asset.pixelWidth) / Double(asset.pixelHeight)
            }
            return item
        }
    }

    /// A quick picture, then a sharp one. Leaving the loop cancels the request.
    func images(for id: String, pixels: CGSize, mode: PHImageContentMode) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            guard PhotoLibraryService.shared.hasReadAccess, let asset = asset(id) else {
                continuation.finish()
                return
            }
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            let request = PHImageManager.default().requestImage(
                for: asset,
                targetSize: pixels,
                contentMode: mode,
                options: options
            ) { image, info in
                if let image { continuation.yield(image) }
                if (info?[PHImageResultIsDegradedKey] as? Bool) != true { continuation.finish() }
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason { PHImageManager.default().cancelImageRequest(request) }
            }
        }
    }

    private func asset(_ id: String) -> PHAsset? {
        if let known = assets.object(forKey: id as NSString) { return known }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        assets.setObject(asset, forKey: id as NSString)
        return asset
    }
}
