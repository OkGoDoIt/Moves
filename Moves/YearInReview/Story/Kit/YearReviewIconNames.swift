import Foundation

/// The mockups' hand-drawn line icons (64 × 64 view box), as SVG path data.
enum YearReviewIconName: String, CaseIterable {
    case calendar, pin, plane, walk, run, car, train, route, steps, globe, star, flame, clock
    case bike, boat, swim, motorbike, bus

    /// The icon for a way of travel, by `YearReviewStats.Mode.id`; nil when there is none
    /// drawn for it and the mode's SF Symbol should be used.
    init?(modeID: String) {
        switch modeID {
        case "automotive": self = .car
        case "walking": self = .walk
        case "running": self = .run
        case "train": self = .train
        case "cycling": self = .bike
        case "boat": self = .boat
        case "swimming": self = .swim
        case "motorbike": self = .motorbike
        case "bus": self = .bus
        case "unknown", "other": self = .route
        default: return nil
        }
    }

    private static func circle(_ cx: Double, _ cy: Double, _ r: Double) -> String {
        "M\(cx - r) \(cy) a\(r) \(r) 0 1 0 \(2 * r) 0 a\(r) \(r) 0 1 0 \(-2 * r) 0 Z "
    }

    private static func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> String {
        "M\(cx - rx) \(cy) a\(rx) \(ry) 0 1 0 \(2 * rx) 0 a\(rx) \(ry) 0 1 0 \(-2 * rx) 0 Z "
    }

    private static func roundedRect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> String {
        "M\(x + r) \(y) h\(w - 2 * r) a\(r) \(r) 0 0 1 \(r) \(r) v\(h - 2 * r) a\(r) \(r) 0 0 1 \(-r) \(r) "
            + "h\(-(w - 2 * r)) a\(r) \(r) 0 0 1 \(-r) \(-r) v\(-(h - 2 * r)) a\(r) \(r) 0 0 1 \(r) \(-r) Z "
    }

    var pathData: String {
        switch self {
        case .calendar:
            return Self.roundedRect(8, 14, 48, 42, 6)
                + "M8 26h48M20 8v12M44 8v12 M18 36h4M30 36h4M42 36h4M18 46h4M30 46h4"
        case .pin:
            return "M32 58s-18-18-18-32a18 18 0 0 1 36 0c0 14-18 32-18 32z " + Self.circle(32, 26, 7)
        case .plane:
            return "M6 36l52-20-14 36-10-14-12 10 2-16z M34 38l24-22"
        case .walk:
            return Self.circle(36, 10, 5) + "M34 18l-8 16 6 8-4 16M26 34l-8 4M34 22l10 8 8-2M32 42l10 14"
        case .run:
            return Self.circle(40, 10, 5) + "M36 18l-10 14 10 6-2 18M26 32l-12-2M38 20l8 12 10-4M34 38l-14 10-8-2"
        case .car:
            return "M8 40v-8l8-12h32l8 12v8z " + Self.circle(20, 44, 6) + Self.circle(44, 44, 6) + "M18 30h28"
        case .train:
            return Self.roundedRect(14, 6, 36, 42, 8) + "M14 28h36M24 56l-6 4M40 56l6 4 "
                + Self.circle(24, 38, 2) + Self.circle(40, 38, 2)
        case .route:
            return Self.circle(14, 48, 6) + "M14 42c0-14 30-4 30-18s-14-10-16-4 "
                + "M48 26s-8-8-8-14a8 8 0 0 1 16 0c0 6-8 14-8 14z"
        case .steps:
            return "M18 40c-6 0-8-10-6-18s8-12 12-8 2 14 0 20-2 6-6 6zM16 46c0 6 8 6 8 0"
                + "M42 28c6 0 8-10 6-18s-8-10-12-6-2 12 0 18 2 6 6 6zM44 34c0 6-8 6-8 0"
        case .globe:
            return Self.circle(32, 32, 24) + Self.ellipse(32, 32, 10, 24) + "M8 32h48M12 20h40M12 44h40"
        case .star:
            return "M32 6l7 16 18 2-13 12 4 18-16-9-16 9 4-18-13-12 18-2z"
        case .flame:
            return "M32 58c-12 0-18-8-18-18 0-12 12-16 10-30 10 6 18 16 16 26 4-2 6-6 6-10 4 6 4 10 4 14 0 10-6 18-18 18z"
        case .clock:
            return Self.circle(32, 32, 24) + "M32 16v16l10 8"
        case .bike:
            return Self.circle(15, 44, 10) + Self.circle(49, 44, 10)
                + "M15 44l11-20h16l7 20M26 24l10 20h-21M22 18h9M40 15h7l2 9"
        case .boat:
            return "M8 40h48l-8 12H16z M32 40V10l16 22H32 M6 59q6-5 12 0t12 0 12 0 12 0"
        case .swim:
            return Self.circle(45, 22, 5) + "M10 36l14-10 10 8 9-3 M6 48q6-5 12 0t12 0 12 0 12 0 M6 58q6-5 12 0t12 0 12 0 12 0"
        case .motorbike:
            return Self.circle(14, 46, 8) + Self.circle(50, 46, 8)
                + "M14 46l10-14h14l12 14M38 32l-4-10h-8M24 32l-6-4M44 24h8"
        case .bus:
            return Self.roundedRect(8, 12, 48, 36, 6) + "M8 30h48M20 12v18M32 12v18M44 12v18 "
                + Self.circle(20, 50, 4) + Self.circle(44, 50, 4)
        }
    }
}
