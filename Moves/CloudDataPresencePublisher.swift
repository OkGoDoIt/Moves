import BackgroundTasks
import CloudDataPresence
import CloudKit
import Combine
import CoreData
import Foundation
import Network
import os
import SwiftData
import SwiftUI

/// Captures mirror events before SwiftData opens the store. Only bounded plain event values
/// are retained; no timer, extra CloudKit operation, or second container is created.
final class MovesMirrorEventBuffer: @unchecked Sendable {
    static let shared = MovesMirrorEventBuffer()
    static let didReceive = Notification.Name("Moves.mirrorEventBuffered")
    struct Entry {
        let id: UUID
        let kind: MovesICloudSyncState.EventKind
        let endDate: Date?
        let succeeded: Bool
        let error: Error?
    }
    private let lock = NSLock()
    private var entries: [Entry] = []
    private var observer: NSObjectProtocol?
    private var running: Set<UUID> = []
    private var lastEventAt = Date()
    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: nil
        ) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            let kind: MovesICloudSyncState.EventKind
            switch event.type { case .setup: kind = .setup; case .import: kind = .download; case .export: kind = .upload; @unknown default: kind = .transfer }
            self?.append(Entry(id: event.identifier, kind: kind, endDate: event.endDate, succeeded: event.succeeded, error: event.error))
        }
    }
    private func append(_ entry: Entry) {
        lock.lock()
        entries.append(entry)
        if entries.count > 128 { entries.removeFirst(entries.count - 128) }
        lastEventAt = Date()
        if entry.endDate == nil { running.insert(entry.id) } else { running.remove(entry.id) }
        lock.unlock()
        NotificationCenter.default.post(name: Self.didReceive, object: nil)
    }

    /// Waits until no import or upload is running and none has started for `quietPeriod`.
    /// - Returns: Whether the mirror went quiet before `limit` or cancellation.
    func waitUntilQuiet(for quietPeriod: Duration, atMost limit: Duration) async -> Bool {
        let deadline = ContinuousClock.now + limit
        let quietSeconds = Double(quietPeriod.components.seconds)
        while ContinuousClock.now < deadline, !Task.isCancelled {
            lock.lock()
            let isQuiet = running.isEmpty && Date().timeIntervalSince(lastEventAt) >= quietSeconds
            lock.unlock()
            if isQuiet { return true }
            try? await Task.sleep(for: .seconds(15))
        }
        return false
    }
    func drain() -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        let result = entries
        entries.removeAll(keepingCapacity: true)
        return result
    }
}

/// When the timeline mirrors to iCloud.
///
/// The mirror was most of Moves' energy on battery (Dec 2026, build 106): every row carries
/// about 3 KB of sync metadata (1.57 GB in a 1.8 GB store), every save during a trip
/// started an upload, and imports or uploads that iOS cut off in the background started over
/// and rewrote gigabytes. Roger's rule: sync is low priority, once or twice a day during
/// downtime, on the charger and Wi-Fi, never in Low Power Mode. A process that starts under
/// those conditions, more than `minimumInterval` after the last sync, opens the store with
/// the mirror; any other opens it local-only. `ICloudSyncBackgroundTask` asks iOS for such a
/// launch while the phone charges, usually overnight. The store keeps its change history
/// either way, so the next mirrored launch uploads everything made in between.
enum ICloudSyncSchedule {
    static let minimumInterval: TimeInterval = 8 * 60 * 60
    /// When a mirrored process last saw the mirror finish its work and go quiet. Unlike the
    /// status screen's last sync, a quick import at launch does not count: the uploads it
    /// owes may still be running when iOS ends the process.
    static let lastSyncedAtKey = "moves.iCloud.lastCompleteSyncAt"

    struct Conditions: Equatable {
        var isCharging: Bool
        var isLowPowerMode: Bool
        var isOnWiFi: Bool
        var lastSyncedAt: Date?
    }

    static func shouldMirror(_ conditions: Conditions, now: Date) -> Bool {
        guard conditions.isCharging, !conditions.isLowPowerMode, conditions.isOnWiFi else { return false }
        guard let lastSyncedAt = conditions.lastSyncedAt else { return true }
        return now.timeIntervalSince(lastSyncedAt) >= minimumInterval
    }

    /// Decided once, when the store opens.
    @MainActor
    static func mirrorsThisProcess(now: Date = .now, device: UIDevice = .current, defaults: UserDefaults = .standard) -> Bool {
        device.isBatteryMonitoringEnabled = true
        let isCharging = isCharging(device.batteryState)
        let isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        // The network is only asked when the rest already allows a sync.
        let conditions = Conditions(
            isCharging: isCharging,
            isLowPowerMode: isLowPowerMode,
            isOnWiFi: isCharging && !isLowPowerMode && currentPathIsWiFi(),
            lastSyncedAt: defaults.object(forKey: lastSyncedAtKey) as? Date
        )
        return shouldMirror(conditions, now: now)
    }

    /// Changes that came into the store from iCloud, on the main queue. The store posts this
    /// notice for the app's own saves too, a batch of fixes included, and `didSave` already
    /// tells screens about those; so a process that does not mirror passes none on.
    @MainActor
    static let arrivals: AnyPublisher<Notification, Never> =
        NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)
            .receive(on: DispatchQueue.main)
            .filter { _ in MainActor.assumeIsolated { MovesApp.privateMirrorIsActive == true } }
            .share()
            .eraseToAnyPublisher()

    static func isCharging(_ state: UIDevice.BatteryState) -> Bool {
        switch state {
        case .charging, .full: return true
        case .unplugged, .unknown: return false
        @unknown default: return false
        }
    }

    /// The first path update arrives within milliseconds; a quarter second is the most the
    /// store open waits for it.
    private static func currentPathIsWiFi() -> Bool {
        let monitor = NWPathMonitor()
        let answered = DispatchSemaphore(value: 0)
        let isWiFi = OSAllocatedUnfairLock(initialState: false)
        monitor.pathUpdateHandler = { path in
            isWiFi.withLock { $0 = path.status == .satisfied && path.usesInterfaceType(.wifi) && !path.isExpensive }
            answered.signal()
        }
        monitor.start(queue: DispatchQueue(label: "Moves.iCloudSync.path"))
        _ = answered.wait(timeout: .now() + 0.25)
        monitor.cancel()
        return isWiFi.withLock { $0 }
    }
}

/// Asks iOS to start Moves on the charger with a network, during downtime, so the store opens
/// with the iCloud mirror, and keeps the process up until the mirror has gone quiet.
enum ICloudSyncBackgroundTask {
    /// Must stay in sync with `BGTaskSchedulerPermittedIdentifiers` in `Info.plist`,
    /// which declares it as `$(PRODUCT_BUNDLE_IDENTIFIER).iCloudSync`.
    static let taskIdentifier = "\(MovesAppIdentity.bundleIdentifier).iCloudSync"
    private static let log = MovesLogger(category: "iCloudSync")

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            handle(task as! BGProcessingTask)
        }
    }

    @discardableResult
    static func schedule(earliestBeginDate: Date? = nil) -> Task<Void, Never> {
        BackgroundProcessingSchedule(
            identifier: taskIdentifier,
            earliestBeginDate: earliestBeginDate,
            requiresExternalPower: true,
            requiresNetworkConnectivity: true
        ).ensureScheduled(when: {
            MovesCloudKitAvailability.allowsPrivateMirror || MovesCloudKitAvailability.waitsForCharger
        })
    }

    private static func handle(_ task: BGProcessingTask) {
        let work = Task { @MainActor in
            _ = try? MovesApp.sharedContainer()
            guard MovesApp.privateMirrorIsActive == true else {
                // This process opened its store local-only: it started off the charger, on
                // cellular, in Low Power Mode, or soon after the last sync. A later launch syncs.
                log.notice("iCloud sync task: this process is local-only; asking again later")
                await schedule(earliestBeginDate: .now.addingTimeInterval(60 * 60)).value
                task.setTaskCompleted(success: false)
                return
            }
            log.notice("iCloud sync task: waiting for the mirror to go quiet")
            let quiet = await MovesMirrorEventBuffer.shared.waitUntilQuiet(for: .seconds(90), atMost: .seconds(25 * 60))
            log.notice("iCloud sync task: \(quiet ? "mirror quiet" : "stopped before the mirror was quiet", privacy: .public)")
            if quiet { UserDefaults.standard.set(Date(), forKey: ICloudSyncSchedule.lastSyncedAtKey) }
            await schedule(earliestBeginDate: .now.addingTimeInterval(ICloudSyncSchedule.minimumInterval)).value
            task.setTaskCompleted(success: quiet)
        }
        task.expirationHandler = { work.cancel() }
    }
}

/// Whether this install may mirror the timeline into the user’s private iCloud.
enum MovesCloudKitAvailability {
    /// Simulator builds always use an in-memory store, so they never mirror.
    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    /// Fail-open when no profile is embedded (App Store). Wildcard profiles without
    /// the container stay local-only.
    static var allowsPrivateMirror: Bool {
        if isSimulator { return false }
        return MovesApp.privateMirrorIsActive ?? MovesApp.allowsCloudKitContainer()
    }

    /// Mirroring is allowed, but this process started off the charger.
    static var waitsForCharger: Bool {
        if isSimulator { return false }
        return MovesApp.privateMirrorWaitsForCharger
    }
}

/// What the private iCloud mirror has reported, as plain values so tests can drive it
/// without a real container.
struct MovesICloudSyncState: Equatable {
    /// What is standing in the way of syncing, in the person's terms.
    enum Problem: Hashable {
        case signedOut
        case storageFull
        case offline
        case other

        /// Reads a mirroring failure, which may wrap the CloudKit error that caused it.
        init(error: Error?) {
            guard let error else { self = .other; return }
            // Core Data can wrap several errors, each with CloudKit partial
            // failures of its own. Inspect the tree without depending on dictionary
            // order, and prefer an actionable account/quota issue over connectivity.
            var queue = [error as NSError]
            var seen = Set<ObjectIdentifier>()
            var problems: Set<Problem> = []
            var index = 0
            while index < queue.count, index < 64 {
                let current = queue[index]
                index += 1
                guard seen.insert(ObjectIdentifier(current)).inserted else { continue }
                if current.domain == CKError.errorDomain {
                    switch CKError.Code(rawValue: current.code) {
                    case .notAuthenticated: problems.insert(.signedOut)
                    case .quotaExceeded: problems.insert(.storageFull)
                    case .networkUnavailable, .networkFailure: problems.insert(.offline)
                    default: break
                    }
                } else if current.domain == NSCocoaErrorDomain, current.code == 134400 {
                    problems.insert(.signedOut)
                } else if current.domain == NSURLErrorDomain,
                          [URLError.notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                           .timedOut, .dnsLookupFailed].contains(URLError.Code(rawValue: current.code)) {
                    problems.insert(.offline)
                }
                var children: [NSError] = []
                if let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError {
                    children.append(underlying)
                }
                if let multiple = current.userInfo["NSMultipleUnderlyingErrors"] as? [NSError] {
                    children.append(contentsOf: multiple)
                }
                if let partial = current.userInfo[CKPartialErrorsByItemIDKey] as? NSDictionary {
                    children.append(contentsOf: partial.allValues.compactMap { $0 as? NSError })
                }
                queue.append(contentsOf: children.prefix(max(64 - queue.count, 0)))
            }
            self = problems.contains(.signedOut) ? .signedOut
                : problems.contains(.storageFull) ? .storageFull
                : problems.contains(.offline) ? .offline : .other
        }
    }

    enum EventKind: Hashable {
        case setup, transfer, download, upload
    }

    var lastSyncedAt: Date?
    var lastUploadedAt: Date?
    var lastDownloadedAt: Date?
    private var stageProblems: [EventKind: Problem] = [:]
    private var accountProblem: Problem?
    var problem: Problem?
    private var activeEventIDs: Set<UUID> = []

    init(lastSyncedAt: Date? = nil, problem: Problem? = nil) {
        self.lastSyncedAt = lastSyncedAt
        self.problem = problem
    }

    var isSyncing: Bool { !activeEventIDs.isEmpty }

    /// The mirror reports each event twice: once when it starts and once with an end date.
    mutating func apply(eventID: UUID, kind: EventKind, endDate: Date?, succeeded: Bool, error: Error?) {
        guard let endDate else {
            activeEventIDs.insert(eventID)
            return
        }
        activeEventIDs.remove(eventID)
        if !succeeded {
            stageProblems[kind] = Problem(error: error)
        } else {
            stageProblems[kind] = nil
            if kind != .setup { lastSyncedAt = max(lastSyncedAt ?? endDate, endDate) }
            if kind == .upload { lastUploadedAt = max(lastUploadedAt ?? endDate, endDate) }
            if kind == .download { lastDownloadedAt = max(lastDownloadedAt ?? endDate, endDate) }
        }
        refreshProblem()
    }

    private mutating func refreshProblem() {
        var problems = Set(stageProblems.values)
        if let accountProblem { problems.insert(accountProblem) }
        problem = problems.contains(.signedOut) ? .signedOut : problems.contains(.storageFull) ? .storageFull
            : problems.contains(.offline) ? .offline : problems.contains(.other) ? .other : nil
    }

    mutating func apply(accountStatus: CKAccountStatus) {
        switch accountStatus {
        case .noAccount, .restricted:
            accountProblem = .signedOut
        case .available:
            accountProblem = nil
        case .couldNotDetermine, .temporarilyUnavailable:
            break
        @unknown default:
            break
        }
        refreshProblem()
    }
}

/// User-facing iCloud state. Avoids CloudKit jargon.
enum MovesICloudStatus: Equatable {
    case simulatorLocalOnly
    case localOnly
    /// Syncs, but only in a process that started on the charger; this one did not.
    case waitingForCharger(lastSyncedAt: Date?)
    case privateICloud(MovesICloudSyncState)

    static func resolve(
        allowsPrivateMirror: Bool,
        isSimulator: Bool,
        waitsForCharger: Bool = false,
        sync: MovesICloudSyncState
    ) -> MovesICloudStatus {
        if isSimulator { return .simulatorLocalOnly }
        if allowsPrivateMirror { return .privateICloud(sync) }
        if waitsForCharger { return .waitingForCharger(lastSyncedAt: sync.lastSyncedAt) }
        return .localOnly
    }

    var title: String {
        switch self {
        case .simulatorLocalOnly, .localOnly:
            return String(localized: "On this iPhone")
        case .privateICloud, .waitingForCharger:
            return String(localized: "Private iCloud")
        }
    }

    var systemImage: String {
        switch self {
        case .simulatorLocalOnly, .localOnly:
            return "iphone"
        case .waitingForCharger(let lastSyncedAt):
            return lastSyncedAt == nil ? "icloud" : "checkmark.icloud"
        case .privateICloud(let sync):
            switch sync.problem {
            case .signedOut:
                return "icloud.slash"
            case .storageFull:
                return "exclamationmark.icloud"
            case .offline, .other, nil:
                if sync.isSyncing { return "arrow.clockwise.icloud" }
                if sync.problem != nil { return "exclamationmark.icloud" }
                return sync.lastSyncedAt == nil ? "icloud" : "checkmark.icloud"
            }
        }
    }

    var needsAttention: Bool {
        guard case .privateICloud(let sync) = self else { return false }
        return sync.problem != nil && !sync.isSyncing
    }

    func detail(now: Date = .now) -> String {
        switch self {
        case .simulatorLocalOnly:
            return String(localized: "This simulator keeps your timeline on this device. Daily Backup can still copy yesterday to iCloud Drive.")
        case .localOnly:
            return String(localized: "This install keeps your timeline on this iPhone. It isn’t mirroring to iCloud. Daily Backup can still copy yesterday to iCloud Drive.")
        case .waitingForCharger(let lastSyncedAt):
            return [
                String(localized: "Syncs while your iPhone charges on Wi-Fi."),
                lastSyncedAt.map { Self.lastSyncedPhrase(for: $0, now: now) },
            ]
            .compactMap { $0 }
            .joined(separator: " ")
        case .privateICloud(let sync):
            switch sync.problem {
            case .signedOut:
                return String(localized: "Not signed in to iCloud. Your timeline stays on this iPhone until you sign in.")
            case .storageFull:
                return String(localized: "Your iCloud storage is full, so new changes stay on this iPhone.")
            case .offline, .other, nil:
                break
            }
            if sync.isSyncing {
                return String(localized: "Syncing now.")
            }
            let lastSynced = sync.lastSyncedAt.map { Self.lastSyncedPhrase(for: $0, now: now) }
            switch sync.problem {
            case .offline:
                return [String(localized: "Waiting for a connection."), lastSynced]
                    .compactMap { $0 }
                    .joined(separator: " ")
            case .other:
                return [String(localized: "Moves will try again."), lastSynced]
                    .compactMap { $0 }
                    .joined(separator: " ")
            default:
                return lastSynced ?? String(localized: "Waiting for the first sync.")
            }
        }
    }

    private static func lastSyncedPhrase(for date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 {
            return String(localized: "Synced just now.")
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        let when = formatter.localizedString(for: date, relativeTo: now)
        return String(localized: "Last synced \(when).")
    }
}

@MainActor
final class MovesCloudDataPresencePublisher: ObservableObject {
    private enum PresenceKeys {
        static let moves = "cloudPresence.moves.v1"
        static let places = "cloudPresence.places.v1"
    }

    private static let lastSyncedAtKey = "moves.iCloud.lastSyncedAt"
    private static let uploadKey = "moves.iCloud.lastUploadedAt"
    private static let downloadKey = "moves.iCloud.lastDownloadedAt"

    private let modelContainer: ModelContainer
    private var pendingPublishTask: Task<Void, Never>?
    private var syncState: MovesICloudSyncState
    private var observers: Set<AnyCancellable> = []

    @Published private(set) var status: MovesICloudStatus

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        var sync = MovesICloudSyncState(
            lastSyncedAt: UserDefaults.standard.object(forKey: Self.lastSyncedAtKey) as? Date
        )
        sync.lastUploadedAt = UserDefaults.standard.object(forKey: Self.uploadKey) as? Date
        sync.lastDownloadedAt = UserDefaults.standard.object(forKey: Self.downloadKey) as? Date
        self.syncState = sync
        self.status = MovesICloudStatus.resolve(
            allowsPrivateMirror: MovesCloudKitAvailability.allowsPrivateMirror,
            isSimulator: MovesCloudKitAvailability.isSimulator,
            waitsForCharger: MovesCloudKitAvailability.waitsForCharger,
            sync: sync
        )
        guard MovesCloudKitAvailability.allowsPrivateMirror else { return }
        observeMirror()
        drainMirrorEvents()
        refreshSyncStatus()
    }

    /// The mirror behind SwiftData reports through `NSPersistentCloudKitContainer`.
    private func observeMirror() {
        NotificationCenter.default
            .publisher(for: MovesMirrorEventBuffer.didReceive)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.drainMirrorEvents() }
            .store(in: &observers)

        NotificationCenter.default
            .publisher(for: .CKAccountChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshSyncStatus()
            }
            .store(in: &observers)
    }

    private func drainMirrorEvents() {
        for event in MovesMirrorEventBuffer.shared.drain() {
            syncState.apply(eventID: event.id, kind: event.kind, endDate: event.endDate,
                            succeeded: event.succeeded, error: event.error)
        }
        UserDefaults.standard.set(syncState.lastSyncedAt, forKey: Self.lastSyncedAtKey)
        UserDefaults.standard.set(syncState.lastUploadedAt, forKey: Self.uploadKey)
        UserDefaults.standard.set(syncState.lastDownloadedAt, forKey: Self.downloadKey)
        publishStatus()
    }

    /// Picks up a sign-in or sign-out made in Settings while Moves was in the background.
    func refreshSyncStatus() {
        publishStatus()
        guard MovesCloudKitAvailability.allowsPrivateMirror else { return }
        Task { [weak self] in
            let container = CKContainer(identifier: MovesAppIdentity.cloudKitContainerIdentifier)
            guard let accountStatus = try? await container.accountStatus() else { return }
            self?.syncState.apply(accountStatus: accountStatus)
            self?.publishStatus()
        }
    }

    private func publishStatus() {
        let status = MovesICloudStatus.resolve(
            allowsPrivateMirror: MovesCloudKitAvailability.allowsPrivateMirror,
            isSimulator: MovesCloudKitAvailability.isSimulator,
            waitsForCharger: MovesCloudKitAvailability.waitsForCharger,
            sync: syncState
        )
        // Every mirror event lands here; views that observe this object re-render only
        // when what they show has changed.
        if status != self.status { self.status = status }
    }

    func publishNow() async {
        pendingPublishTask?.cancel()
        await publishCurrentCounts()
    }

    func publishSoon() {
        pendingPublishTask?.cancel()
        pendingPublishTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }

            guard !Task.isCancelled else { return }
            await self?.publishCurrentCounts()
        }
    }

    private func publishCurrentCounts() async {
        let context = ModelContext(modelContainer)

        do {
            let placeCount = try context.fetchCount(FetchDescriptor<VisitPlace>.live())
            let moveCount = try context.fetchCount(FetchDescriptor<MoveSegment>.live())

            CloudDataPresenceStore.publish(
                recordCountsByKey: [
                    PresenceKeys.places: placeCount,
                    PresenceKeys.moves: moveCount,
                ]
            )
        } catch {
            print("Failed to publish CloudDataPresence counts: \(error.localizedDescription)")
        }
    }
}

/// Settings card for iCloud mirroring plus a jump to Daily Backup.
struct ICloudSettingsCard: View {
    @ObservedObject var publisher: MovesCloudDataPresencePublisher
    let onOpenDailyBackup: () -> Void

    var body: some View {
        SettingsCard(title: String(localized: "iCloud")) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: publisher.status.systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(publisher.status.needsAttention ? Color.orange : MovesPalette.routeTracking)
                    .symbolRenderingMode(.hierarchical)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(publisher.status.title)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                    Text(publisher.status.detail())
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
            }

            if case .privateICloud(let sync) = publisher.status {
                if let uploaded = sync.lastUploadedAt {
                    LabeledContent(String(localized: "Last upload")) { Text(uploaded, style: .relative).font(.caption) }
                }
                if let downloaded = sync.lastDownloadedAt {
                    LabeledContent(String(localized: "Last download")) { Text(downloaded, style: .relative).font(.caption) }
                }
            }

            Button(action: onOpenDailyBackup) {
                HStack {
                    Label(String(localized: "Daily Backup"), systemImage: "externaldrive.badge.icloud")
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, 4)
            .accessibilityHint(String(localized: "Scrolls to nightly iCloud Drive backup"))
        }
        .onAppear {
            publisher.refreshSyncStatus()
        }
    }
}
