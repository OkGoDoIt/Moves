import CoreLocation
import SwiftUI

/// Shared measurements for the iOS 26 floating tab bar.
///
/// TabView already contributes a bottom safe-area inset. Timeline content only
/// needs a few points of breathing room; map overlays ignore that inset and
/// need an explicit lift so Path / remarks stay above the tab pill.
enum MovesChromeMetrics {
    /// Extra space under mode chips so they are not flush with the tab bar.
    static let timelineTabBarBreathingRoom: CGFloat = 8

    /// Extra list/scroll padding so the last row sits above the floating tab pill.
    static let floatingTabBarClearance: CGFloat = 108

    /// Minimum overlay lift when a full-screen map does not inherit TabView's inset.
    static let detailOverlayTabBarClearance: CGFloat = 64
}

extension View {
    /// Keeps List and ScrollView content out from under the iOS 26 floating tab pill.
    ///
    /// TabView’s liquid-glass bar overlays the tab. `safeAreaInset` / `contentMargins`
    /// only add extra scroll range, so mid-list rows still draw through the pill.
    /// A layout sibling shrinks the viewport instead.
    func movesFloatingTabBarClearance() -> some View {
        // An inset, not a spacer: rows keep scrolling under the floating bar and the last
        // one can still scroll clear of it.
        safeAreaPadding(.bottom, MovesChromeMetrics.floatingTabBarClearance)
    }
}

/// Formatters made once per key and shared. Foundation's formatters are safe to read
/// from any thread once set up; only the table itself needs the lock.
final class FormatterCache<Value: AnyObject>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Value] = [:]

    func value(for key: String, make: () -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        if let value = values[key] { return value }
        let value = make()
        values[key] = value
        return value
    }
}

/// Compact storyline clock that never wraps “AM” / “PM” onto a second glyph.
enum StorylineClock {
    /// Whether `locale` displays a 12-hour period (AM/PM) next to the time.
    static func usesTwelveHourClock(locale: Locale = .autoupdatingCurrent) -> Bool {
        switch locale.hourCycle {
        case .oneToTwelve, .zeroToEleven:
            return true
        case .oneToTwentyFour, .zeroToTwentyThree:
            return false
        @unknown default:
            return DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?
                .contains("a") ?? false
        }
    }

    /// Hour and minute only, so the period can sit on its own line.
    static func hourMinuteText(
        from date: Date,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        hourMinuteFormatter(locale: locale, timeZone: timeZone).string(from: date)
    }

    /// Every storyline row shows two of these on each render. Making the formatter and
    /// resolving its template each time cost more than the rest of the row.
    private static let formatters = FormatterCache<DateFormatter>()

    private static func hourMinuteFormatter(locale: Locale, timeZone: TimeZone) -> DateFormatter {
        formatters.value(for: "\(locale.identifier)|\(timeZone.identifier)") {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.setLocalizedDateFormatFromTemplate("Jmm")
            return formatter
        }
    }

    /// Locale AM/PM symbol when the locale uses a 12-hour clock; otherwise `nil`.
    static func periodText(
        from date: Date,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String? {
        guard usesTwelveHourClock(locale: locale) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: date)
        let symbol = hour < 12 ? locale.calendar.amSymbol : locale.calendar.pmSymbol
        let text = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

/// Timeline tab: wraps day paging so capture stays above the tab bar, and
/// hosts the header, mode chips, and moment-jump helpers that WS0
/// left as a placeholder.
struct TimelineTabView: View {
    var body: some View {
        ContentView()
    }
}

// MARK: - Day header

/// Weekday, date, live-now, and the day’s place / move / distance summary.
struct DayHeaderView: View {
    let day: DayTimeline
    let canGoOlder: Bool
    let canGoNewer: Bool
    let onOlder: () -> Void
    let onNewer: () -> Void
    let onJumpToDate: () -> Void
    @EnvironmentObject private var health: HealthSummaryStore
    /// A trip whose length changed on another context (the rebuild, a matched route) does
    /// not redraw this view by itself, and the totals stayed at the day's first figure.
    @State private var savesSeen = 0

    private var isToday: Bool {
        Calendar.autoupdatingCurrent.isDateInToday(day.dayStart)
    }

    /// "8,412 steps" from Apple Health, when the person has turned that on and the day is known.
    private var stepsText: String? {
        health.daySummary(forDayKey: day.dayKey)?.steps.map(HealthSummaryText.steps)
    }

    private var totalDistanceMeters: CLLocationDistance {
        day.moves.reduce(0) { $0 + max($1.distanceMeters, 0) }
    }

    private var statsText: String {
        let places = String(localized: "\(day.uniqueLocationCount) places")
        let moves = String(localized: "\(day.moves.count) moves")
        var parts = [places, moves]
        if totalDistanceMeters > 1 {
            parts.append(Measurement(value: totalDistanceMeters, unit: UnitLength.meters)
                .formatted(.measurement(width: .abbreviated, usage: .road)))
        }
        return parts.joined(separator: " · ")
    }

    /// The day's clock when it is not the phone's, so its times read as local ones.
    private var zoneText: String? { day.foreignTimeZoneAbbreviation }

    private func withZone(_ text: String) -> String {
        zoneText.map { "\(text) · \($0)" } ?? text
    }

    var body: some View {
        let _ = savesSeen
        HStack(spacing: 10) {
            Button(action: onOlder) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .frostedCircle(enabled: canGoOlder)
            .disabled(!canGoOlder)
            .accessibilityLabel(String(localized: "Previous day"))

            Button(action: onJumpToDate) {
                VStack(spacing: 3) {
                    // The whole date always shows: the long form when it fits, else the short one.
                    ViewThatFits(in: .horizontal) {
                        dateText(.dateTime.weekday(.wide).day().month(.wide))
                        dateText(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                        dateText(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                            .minimumScaleFactor(0.7)
                    }

                    HStack(spacing: 6) {
                        if isToday {
                            LiveNowBadge()
                        }
                        // Steps are the first thing to go when the line is tight.
                        // The zone stays when the line is tight; steps go first.
                        ViewThatFits(in: .horizontal) {
                            if let stepsText {
                                statsLine(withZone("\(statsText) · \(stepsText)"))
                            }
                            statsLine(withZone(statsText))
                                .minimumScaleFactor(0.85)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .task(id: day.dayKey) {
                health.requestDay(day.dayStart)
            }
            .accessibilityLabel(String(localized: "Jump to Date & Time"))
            .accessibilityHint(String(localized: "Opens the date and time picker"))

            Button(action: onNewer) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .frostedCircle(enabled: canGoNewer)
            .disabled(!canGoNewer)
            .accessibilityLabel(String(localized: "Next day"))
        }
        .onReceive(ContentView.historyChanges) { _ in savesSeen += 1 }
    }

    private func statsLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private func dateText(_ format: Date.FormatStyle) -> some View {
        // The day's own date: `dayStart` is midnight where it happened, which on the
        // phone's clock can fall on the date before.
        Text(day.calendarDate(), format: format)
            .font(.system(size: 18, weight: .semibold, design: .rounded))
            .foregroundStyle(.primary)
            .lineLimit(1)
    }

}

/// "Now 5:18 PM" beside today's totals.
///
/// Not a `TimelineView`: inside the day header one kept the whole screen laying itself out on
/// every frame for as long as today was showing (about 75% of the main thread, iOS 27), which
/// also made sheets over it drop touches. It changes once a minute, so it keeps its own time.
private struct LiveNowBadge: View {
    @State private var now = Date.now

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(MovesPalette.routeTracking)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)

            Text(String(localized: "Now"))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)

            Text(now, format: .dateTime.hour().minute())
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 1)
        .background(.thinMaterial, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(String(localized: "Live now"))
        .task {
            while !Task.isCancelled {
                now = .now
                let untilNextMinute = 60 - now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
                try? await Task.sleep(for: .seconds(untilNextMinute))
            }
        }
    }
}

// MARK: - Activity chips

/// Compact height for the Timeline mode-filter chips (not the old 88pt bubbles).
enum ActivityChipSizing {
    static let rowHeight: CGFloat = 40
}

/// One transport mode’s moving time and distance for the chip row.
struct ActivityBubbleMetric: Identifiable, Equatable {
    let mode: TransportMode
    let duration: TimeInterval
    let distanceMeters: CLLocationDistance

    var id: String { mode.rawValue }

    /// Trips without a known mode share one chip, so the chips add up to the day's total.
    var title: String { mode == .unknown ? String(localized: "Other") : mode.title }
    var chipTitle: String { mode == .unknown ? String(localized: "Other") : mode.chipTitle }
    var symbolName: String { mode.symbolName }
    var tint: Color { MovesPalette.transport(mode) }
}

enum ActivityBubbleMetrics {
    /// The chip a trip counts towards. Trips with no known way of moving go under Other.
    static func chipMode(for mode: TransportMode) -> TransportMode {
        switch mode {
        case .stationary, .unknown:
            return .unknown
        case .walking, .running, .swimming, .cycling, .automotive, .train, .plane, .boat:
            return mode
        }
    }

    /// Groups a day’s moves by `TransportMode`. Every trip counts towards one chip, so the
    /// chips add up to the day's distance in the header; Other comes last.
    static func make(from dayTimeline: DayTimeline) -> [ActivityBubbleMetric] {
        // A trip in parts counts each part towards its own mode's chip.
        make(from: dayTimeline.moves.flatMap(\.modeBreakdown).map { ($0.mode, $0.duration, $0.distanceMeters) })
    }

    static func make(from moves: [(mode: TransportMode, duration: TimeInterval, distance: CLLocationDistance)]) -> [ActivityBubbleMetric] {
        var durationByMode: [TransportMode: TimeInterval] = [:]
        var distanceByMode: [TransportMode: CLLocationDistance] = [:]

        for move in moves {
            let mode = chipMode(for: move.mode)
            durationByMode[mode, default: 0] += move.duration
            distanceByMode[mode, default: 0] += max(move.distance, 0)
        }

        let ordered = TransportMode.allCases.filter { $0 != .unknown && $0 != .stationary } + [.unknown]
        return ordered.compactMap { mode in
            let duration = durationByMode[mode] ?? 0
            let distance = distanceByMode[mode] ?? 0
            guard duration > 0 || distance > 0 else { return nil }
            return ActivityBubbleMetric(mode: mode, duration: duration, distanceMeters: distance)
        }
    }
}

/// Horizontal row of mode chips. Tap filters the day map to that mode;
/// tapping the active chip again clears the filter.
struct ActivityBubblesView: View {
    let metrics: [ActivityBubbleMetric]
    @Binding var filteredModes: Set<TransportMode>

    var body: some View {
        if metrics.isEmpty {
            EmptyView()
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(metrics) { metric in
                        chip(for: metric)
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: ActivityChipSizing.rowHeight)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(String(localized: "Day activity"))
        }
    }

    private func chip(for metric: ActivityBubbleMetric) -> some View {
        let isSelected = filteredModes.contains(metric.mode)
        let duration = DurationFormatter.text(for: metric.duration)
        let distance = Measurement(value: max(metric.distanceMeters, 0), unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
        let hasDistance = metric.distanceMeters >= 1

        return Button {
            withAnimation(.snappy(duration: 0.22)) {
                if filteredModes == [metric.mode] {
                    filteredModes = []
                } else {
                    filteredModes = [metric.mode]
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: metric.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                VStack(alignment: .leading, spacing: 0) {
                    Text(hasDistance ? distance : duration)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Text(hasDistance ? "\(metric.chipTitle) · \(duration)" : metric.chipTitle)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .opacity(0.85)
                }
                .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.white : metric.tint)
            .padding(.leading, 11)
            .padding(.trailing, 14)
            .frame(height: ActivityChipSizing.rowHeight - 2)
            .background {
                Capsule()
                    .fill(isSelected ? metric.tint : metric.tint.opacity(0.12))
            }
            .overlay {
                Capsule()
                    .stroke(metric.tint.opacity(isSelected ? 0 : 0.45), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(metric.title)
        .accessibilityValue("\(duration), \(distance)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(String(localized: "Filters the map to this way of moving"))
    }
}

// MARK: - Moment jump

/// Maps a `TimelineLocator` result onto a storyline row id and map selection
/// so Jump to Time can scroll and highlight.
enum TimelineMomentJump {
    struct Target: Equatable {
        let entryID: String
        let mapSelection: TimelineMapSelection
        let visitID: UUID?
        let moveID: UUID?
    }

    /// Visit and move results highlight that item; gaps fall back to the
    /// nearest neighbour (the last known item, then the next).
    static func target(from result: TimelineLocator.Result) -> Target? {
        switch result {
        case .visit(let visit):
            return target(forVisit: visit)
        case .move(let move, _, _):
            return target(forMove: move)
        case .gap(let before, let after):
            if let before {
                return target(from: before)
            }
            if let after {
                return target(from: after)
            }
            return nil
        }
    }

    static func target(from item: TimelineLocator.Item) -> Target {
        switch item {
        case .visit(let visit):
            return target(forVisit: visit)
        case .move(let move):
            return target(forMove: move)
        }
    }

    static func target(forVisit visit: VisitPlace) -> Target {
        Target(
            entryID: "place-\(visit.id.uuidString)",
            mapSelection: .place(visit.id),
            visitID: visit.id,
            moveID: nil
        )
    }

    static func target(forMove move: MoveSegment) -> Target {
        Target(
            entryID: "move-\(move.id.uuidString)",
            mapSelection: .move(move.id),
            visitID: nil,
            moveID: move.id
        )
    }
}

/// Parses `moves://at/ISO8601` (and `moves://at?t=`) into a moment.
enum TimelineDeepLink {
    static func moment(from url: URL) -> Date? {
        guard url.scheme?.lowercased() == "moves" else { return nil }
        guard url.host?.lowercased() == "at" else { return nil }

        var raw = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if raw.isEmpty {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            raw = items.first(where: { $0.name == "t" || $0.name == "at" })?.value ?? ""
        }
        raw = raw.replacingOccurrences(of: " ", with: "+")
        guard !raw.isEmpty else { return nil }
        return parseTimestamp(raw)
    }

    static func parseTimestamp(_ raw: String) -> Date? {
        if !raw.contains("T"), raw.count == 10 {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = Calendar.autoupdatingCurrent.timeZone
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.date(from: raw).map { Calendar.autoupdatingCurrent.startOfDay(for: $0) }
        }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) {
            return date
        }

        let internet = ISO8601DateFormatter()
        internet.formatOptions = [.withInternetDateTime]
        if let date = internet.date(from: raw) {
            return date
        }

        let local = ISO8601DateFormatter()
        local.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        local.timeZone = Calendar.autoupdatingCurrent.timeZone
        return local.date(from: raw)
    }
}

// MARK: - Compact map callout

/// Small capsule shown on the hero map when a place or move is selected.
struct TimelineMapCallout: View {
    let title: String
    let subtitle: String
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule()
                .stroke(MovesPalette.border, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
    }
}

/// Lightweight navigation over every calendar day, including gaps with no stored timeline.
struct TimelineBrowsingDay: Equatable, Sendable {
    let dayStart: Date
    /// Stored: the pager reads the key of every day on each redraw, and working one out takes
    /// a calendar and a formatted string.
    let dayKey: String

    init(dayStart: Date) {
        self.dayStart = dayStart
        dayKey = DayTimeline.makeDayKey(for: dayStart)
    }

    static func days(from start: Date, through end: Date, calendar: Calendar = .current) -> [Self] {
        var result: [Self] = []
        var date = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        while date <= last {
            result.append(Self(dayStart: date))
            guard let next = calendar.date(byAdding: .day, value: 1, to: date), next > date else { break }
            date = next
        }
        return result
    }
}
