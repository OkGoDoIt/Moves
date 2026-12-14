import CoreText
import SwiftUI
import UIKit

/// The story's typefaces, bundled as TTF files and registered for this process the first
/// time a frame needs them (no Info.plist entry, so nothing else in Moves changes).
///
/// PostScript names, read from the files:
///   PermanentMarker-Regular   titles (Apache 2.0)
///   Caveat-Bold               handwriting (OFL)
///   BarlowCondensed-SemiBold  caps labels (OFL)
///   BarlowCondensed-ExtraBold numbers (OFL)
///   SpaceGrotesk-Medium       neon text (OFL)
///   SpaceGrotesk-Bold         neon numbers (OFL)
enum YearReviewFonts {
    static let files = [
        "PermanentMarker-Regular",
        "Caveat-Bold",
        "BarlowCondensed-SemiBold",
        "BarlowCondensed-ExtraBold",
        "SpaceGrotesk-Medium",
        "SpaceGrotesk-Bold"
    ]

    private static let registration: Void = {
        for name in files {
            guard UIFont(name: name, size: 12) == nil else { continue }
            let url = Bundle.main.url(forResource: name, withExtension: "ttf")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
            guard let url else { continue }
            // Already registered is the only failure worth expecting; either way the
            // availability check below decides whether the face is used.
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    /// Safe to call from anywhere, any number of times.
    static func registerIfNeeded() {
        _ = registration
    }

    private static var availability: [String: Bool] = [:]
    private static let lock = NSLock()

    static func isAvailable(_ postScriptName: String) -> Bool {
        registerIfNeeded()
        lock.lock()
        defer { lock.unlock() }
        if let known = availability[postScriptName] { return known }
        let found = UIFont(name: postScriptName, size: 12) != nil
        availability[postScriptName] = found
        return found
    }
}

/// Fonts by role, at a fixed size in the frame's 1080 × 1920 design space (they must not
/// follow Dynamic Type: the frame is a picture). A face that is missing falls back to a
/// system design close to it, so a frame is never blank.
enum YearReviewFont {
    /// Titles: Permanent Marker.
    static func marker(_ size: CGFloat) -> Font {
        custom("PermanentMarker-Regular", size, fallback: .system(size: size * 0.92, weight: .black, design: .rounded))
    }

    /// Handwriting: Caveat Bold.
    static func hand(_ size: CGFloat) -> Font {
        custom("Caveat-Bold", size, fallback: .system(size: size * 0.72, weight: .semibold, design: .rounded).italic())
    }

    /// Big numbers: Barlow Condensed ExtraBold.
    static func number(_ size: CGFloat) -> Font {
        custom("BarlowCondensed-ExtraBold", size,
               fallback: .system(size: size * 0.9, weight: .heavy).width(.condensed))
    }

    /// Caps labels: Barlow Condensed SemiBold.
    static func caps(_ size: CGFloat) -> Font {
        custom("BarlowCondensed-SemiBold", size,
               fallback: .system(size: size * 0.9, weight: .semibold).width(.condensed))
    }

    /// Neon text: Space Grotesk Medium.
    static func neon(_ size: CGFloat) -> Font {
        custom("SpaceGrotesk-Medium", size, fallback: .system(size: size, weight: .medium))
    }

    /// Neon numbers and titles: Space Grotesk Bold.
    static func neonBold(_ size: CGFloat) -> Font {
        custom("SpaceGrotesk-Bold", size, fallback: .system(size: size, weight: .bold))
    }

    private static func custom(_ name: String, _ size: CGFloat, fallback: Font) -> Font {
        YearReviewFonts.isAvailable(name) ? Font.custom(name, fixedSize: size) : fallback
    }
}
