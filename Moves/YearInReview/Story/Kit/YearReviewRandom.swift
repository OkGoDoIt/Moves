import CoreGraphics
import Foundation

/// Seeded randomness for the story frames. Nothing in a frame may use the system
/// generator: a frame has to draw the same on screen, in the share image, and tomorrow.
struct YearReviewRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &+ 0x9E37_79B9_7F4A_7C15
    }

    /// SplitMix64.
    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0..<1
    mutating func unit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }

    mutating func range(_ low: Double, _ high: Double) -> Double {
        low + (high - low) * unit()
    }

    /// A stable seed from text, so a city or country always gets the same wobble.
    static func seed(for text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}

/// The small generator the mockups used for brush strokes and barcodes
/// (`seed = (seed * 9301 + 49297) % 233280`), kept so those shapes match the designs.
struct YearReviewLCG {
    private(set) var seed: Int

    init(seed: Int) {
        self.seed = seed
    }

    mutating func step() -> Int {
        seed = (seed * 9301 + 49297) % 233_280
        return seed
    }

    /// 0..<n
    mutating func next(_ n: Double) -> Double {
        Double(step()) / 233_280.0 * n
    }
}

/// Smooth two-dimensional noise, standing in for the SVG turbulence the mockups displaced
/// their edges with.
enum YearReviewNoise {
    private static func lattice(_ x: Int, _ y: Int, _ seed: UInt32) -> Double {
        let xi = UInt32(truncatingIfNeeded: x)
        let yi = UInt32(truncatingIfNeeded: y)
        var h: UInt32 = xi &* 374_761_393
        h = h &+ yi &* 668_265_263
        h = h &+ seed &* 2_246_822_519
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h = h ^ (h >> 16)
        return Double(h) / Double(UInt32.max)
    }

    private static func smooth(_ t: Double) -> Double {
        t * t * (3.0 - 2.0 * t)
    }

    /// One octave, -1...1.
    static func value(_ x: Double, _ y: Double, seed: UInt32) -> Double {
        let fx = x.rounded(.down)
        let fy = y.rounded(.down)
        let ix = Int(fx)
        let iy = Int(fy)
        let tx = smooth(x - fx)
        let ty = smooth(y - fy)
        let a = lattice(ix, iy, seed)
        let b = lattice(ix + 1, iy, seed)
        let c = lattice(ix, iy + 1, seed)
        let d = lattice(ix + 1, iy + 1, seed)
        let top = a + (b - a) * tx
        let bottom = c + (d - c) * tx
        return (top + (bottom - top) * ty) * 2.0 - 1.0
    }

    /// Two octaves, roughly -1...1.
    static func fractal(_ x: Double, _ y: Double, seed: UInt32) -> Double {
        let low = value(x, y, seed: seed)
        let high = value(x * 2.0, y * 2.0, seed: seed &+ 101)
        return (low + high * 0.5) / 1.5
    }

    /// How far to push the point at `point`: `frequency` in cycles per point, like the
    /// filter's `baseFrequency`; `amplitude` is the furthest a point moves on each axis.
    static func displacement(at point: CGPoint, frequency: Double, amplitude: Double, seed: UInt32) -> CGSize {
        let x = Double(point.x) * frequency
        let y = Double(point.y) * frequency
        let dx = fractal(x, y, seed: seed)
        let dy = fractal(x + 37.7, y + 11.3, seed: seed &+ 7919)
        return CGSize(width: dx * amplitude, height: dy * amplitude)
    }
}
