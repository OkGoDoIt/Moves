import Darwin
import Foundation
import OSLog
import UIKit

extension Notification.Name {
    /// Posted on the main thread when the app should drop what it can rebuild. The object is a
    /// `MemoryRelief.Reason`.
    static let movesReleaseRebuildableMemory = Notification.Name("MovesReleaseRebuildableMemory")
}

/// Drops what the app can rebuild once it has left the screen, and on every memory warning.
///
/// iOS ends the largest background app first, and Moves stays in the background all day to
/// record. After the Map, Timeline, and Insights had been used, the phone's heartbeat lines
/// showed 300–600 MB held there for hours, and twice the app was ended mid-afternoon.
///
/// Owners of rebuildable state (map bitmaps and tile connections, day-map snapshots and
/// routes, Places and Insights records) observe `movesReleaseRebuildableMemory` and keep only
/// what is on screen, so returning shows the same picture at once and the rest comes back
/// as it is needed. Then the freed pages go back to the system: memory the app has freed
/// still counts against it until then, and big jobs (a tile build, a stay rebuild, a read
/// of the whole history) leave freed pages behind.
@MainActor
enum MemoryRelief {
    enum Reason: String, Sendable {
        case background
        case memoryWarning = "memory warning"
    }

    /// Leaving must stay instant (the watchdog ends an app whose main thread is busy while its
    /// scene goes to the background), so the release waits until the leave is over. A
    /// background-task assertion keeps the app running until it is done, since without a
    /// location session iOS suspends it about a second and a half after it leaves.
    static let backgroundDelay: Duration = .seconds(1)
    /// While away, freed pages are handed back at most this often, and only past this size.
    nonisolated static let trimInterval: TimeInterval = 60
    nonisolated static let trimThresholdMegabytes: Double = 120

    nonisolated static let log = Logger(subsystem: MovesAppIdentity.bundleIdentifier, category: "Memory")

    private static var pendingRelease: Task<Void, Never>?
    private static var warningObserver: NSObjectProtocol?
    private nonisolated static let lastTrim = OSAllocatedUnfairLock<Date?>(initialState: nil)

    /// Listens for memory warnings for the life of the process.
    static func start() {
        guard warningObserver == nil else { return }
        warningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                // Away from the screen a warning gets everything the background release drops.
                let reason: Reason = UIApplication.shared.applicationState == .background ? .background : .memoryWarning
                Task { @MainActor in await release(reason) }
            }
        }
    }

    /// Called on every scene phase change: a release is scheduled for the background and
    /// called off when the app comes back first.
    static func sceneChanged(isBackground: Bool, isActive: Bool) {
        if isActive {
            pendingRelease?.cancel()
            pendingRelease = nil
            return
        }
        guard isBackground, pendingRelease == nil else { return }
        let assertion = BackgroundAssertion(name: "Release rebuildable memory")
        pendingRelease = Task { @MainActor in
            defer { assertion.end() }
            try? await Task.sleep(for: backgroundDelay)
            guard !Task.isCancelled else { return }
            pendingRelease = nil
            guard UIApplication.shared.applicationState == .background else { return }
            await release(.background)
        }
    }

    /// Tells every owner to drop what it can rebuild, then returns the freed pages.
    static func release(_ reason: Reason) async {
        let started = ContinuousClock.now
        let before = MapPerformanceProbe.memoryMegabytes()
        NotificationCenter.default.post(name: .movesReleaseRebuildableMemory, object: reason)
        DayMapRouteCache.removeAll()
        TimelineMapSnapshotPool.shared.releaseCaches()
        let mainThread = Int((ContinuousClock.now - started) / .milliseconds(1))
        // Work cancelled on the way out lets go of its buffers a moment later.
        try? await Task.sleep(for: .seconds(1))
        await returnFreePages(
            label: "Released rebuildable memory (\(reason.rawValue), \(mainThread) ms on the main thread)",
            before: before
        )
    }

    /// Hands freed pages back while the app is away. Background work (the stay rebuild after
    /// each batch of fixes, photo checks, imports) frees what it allocates, but the pages stay
    /// counted against the app until they are returned. The capture heartbeats call this.
    nonisolated static func trimWhileAway() {
        let now = Date()
        let isDue = lastTrim.withLock { last -> Bool in
            if let last, now.timeIntervalSince(last) < trimInterval { return false }
            last = now
            return true
        }
        guard isDue else { return }
        let before = MapPerformanceProbe.memoryMegabytes()
        guard before > trimThresholdMegabytes else { return }
        Task.detached(priority: .utility) {
            await returnFreePages(label: "Returned free memory", before: before)
        }
    }

    private nonisolated static func returnFreePages(label: String, before: Double) async {
        lastTrim.withLock { $0 = Date() }
        await Task.detached(priority: .utility) {
            // Gives every malloc zone the chance to return its free pages.
            _ = malloc_zone_pressure_relief(nil, 0)
            let after = MapPerformanceProbe.memoryMegabytes()
            log.notice("\(label, privacy: .public): \(Int(before), privacy: .public) → \(Int(after), privacy: .public) MB")
        }.value
    }
}

/// A `UIApplication` background task that ends once, whether its work finishes or iOS
/// calls time first.
@MainActor
private final class BackgroundAssertion {
    private var identifier: UIBackgroundTaskIdentifier = .invalid

    init(name: String) {
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}
