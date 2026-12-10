//
//  MovesApp.swift
//  Moves
//
//  Created by Holger Krupp on 23.07.24.
//

import SwiftUI
import SwiftData
import AppIntents
import BackgroundTasks
import OSLog
import UIKit
import UserNotifications

final class MovesAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        application.applicationSupportsShakeToEdit = true
        UNUserNotificationCenter.current().delegate = self
        DailyTimelineBackup.registerBackgroundTask()
        ShareMapAggregateBackgroundTask.register()
        RouteMatchBackgroundTask.register()
        PlaceGeocodeBackfill.register()
        PhotoHistoryBackgroundTask.register()
        DurableImportQueue.registerBackgroundTask()
        MapTileBackgroundTask.register()
        ICloudSyncBackgroundTask.register()
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

@MainActor
final class AppUndoController: ObservableObject {
    let manager = UndoManager()
}

@main
struct MovesApp: App {
    @UIApplicationDelegateAdaptor(MovesAppDelegate.self) private var appDelegate
    private static let cloudKitContainerIdentifier = MovesAppIdentity.cloudKitContainerIdentifier
    private static var processContainer: ModelContainer?
    static private(set) var privateMirrorIsActive: Bool?
    /// The mirror is allowed, but this process started off the charger and runs without it.
    static private(set) var privateMirrorWaitsForCharger = false
    @State private var startup: Result<MovesRuntime, Error>

    init() {
        LaunchLog.mark("App init")
        if !ProcessInfo.processInfo.isRunningUnitTests { LaunchLog.watchMainThread() }
        _startup = State(initialValue: Result { try Self.openRuntime() })
    }

    var body: some Scene {
        WindowGroup {
            switch startup {
            case .success(let runtime):
                MovesRunningContent(runtime: runtime)
            case .failure:
                ContentUnavailableView {
                    Label("Timeline couldn’t be opened", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("Try again to reopen your saved history.")
                } actions: {
                    Button("Try again") { startup = Result { try Self.openRuntime() } }
                }
            }
        }
    }

    private static func openRuntime() throws -> MovesRuntime {
        // An iOS location wake can end during a cold launch. Protect the store open
        // and the runtime's synchronous history reads until they release their locks.
        let backgroundTime = CaptureBackgroundTime.application
        var task: Int?
        func endBackgroundTime() {
            guard let identifier = task else { return }
            task = nil
            backgroundTime.end(identifier)
        }
        if !ProcessInfo.processInfo.isRunningUnitTests {
            task = backgroundTime.begin("Open Moves timeline", endBackgroundTime)
        }
        defer { endBackgroundTime() }
        return MovesRuntime(container: try sharedContainer())
    }

    /// The store's one container for this process.
    ///
    /// Background tasks launch alongside the app, and a second container would mean a
    /// second CloudKit mirror and a second coordinator on one file, with neither told
    /// about the other's deletes.
    static func sharedContainer() throws -> ModelContainer {
        if let processContainer { return processContainer }
        _ = MovesMirrorEventBuffer.shared
        let container = try LaunchLog.measure("Open store") { try makeModelContainer() }
        processContainer = container
        return container
    }

    private static func makeModelContainer() throws -> ModelContainer {
        let timelineSchema = Schema(MovesTimelineSchema.models)
        let cacheSchema = Schema([ShareMapAggregate.self])
        let schema = Schema(MovesTimelineSchema.models + [ShareMapAggregate.self])

        let cacheConfiguration: ModelConfiguration
        #if targetEnvironment(simulator)
        privateMirrorIsActive = false
        // Opens a copy of a real store, to check a change against real history.
        if let path = ProcessInfo.processInfo.environment["MOVES_SIMULATOR_STORE"] {
            let storeURL = URL(fileURLWithPath: path)
            let cacheURL = storeURL.deletingLastPathComponent().appendingPathComponent("ShareMapCache.store")
            return try ModelContainer(
                for: schema,
                configurations: [
                    ModelConfiguration(schema: timelineSchema, url: storeURL, cloudKitDatabase: .none),
                    ModelConfiguration("ShareMapCache", schema: cacheSchema, url: cacheURL, cloudKitDatabase: .none),
                ]
            )
        }
        let modelConfiguration = ModelConfiguration(
            schema: timelineSchema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        cacheConfiguration = ModelConfiguration(
            "ShareMapCache",
            schema: cacheSchema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(
            for: schema,
            configurations: [modelConfiguration, cacheConfiguration]
        )
        SimulatorDemoDataSeeder.seedIfNeeded(in: container)
        return container
        #else
        cacheConfiguration = ModelConfiguration(
            "ShareMapCache",
            schema: cacheSchema,
            cloudKitDatabase: .none
        )
        let allowsMirror = allowsCloudKitContainer()
        // iCloud sync runs only in a process that starts on the charger and Wi-Fi, out of Low
        // Power Mode, and not soon after the last sync (see ICloudSyncSchedule).
        let mirrors = allowsMirror && ICloudSyncSchedule.mirrorsThisProcess()
        let cloudKitDatabase: ModelConfiguration.CloudKitDatabase =
            mirrors ? .private(Self.cloudKitContainerIdentifier) : .none
        do {
            let container = try ModelContainer(
                for: schema,
                configurations: [
                    ModelConfiguration(schema: timelineSchema, cloudKitDatabase: cloudKitDatabase),
                    cacheConfiguration,
                ]
            )
            privateMirrorIsActive = mirrors
            privateMirrorWaitsForCharger = allowsMirror && !mirrors
            LaunchLog.mark(mirrors ? "iCloud sync on: charging on Wi-Fi" : allowsMirror ? "iCloud sync waits for the charger and Wi-Fi" : "iCloud sync not available")
            return container
        } catch {
            privateMirrorIsActive = false
            privateMirrorWaitsForCharger = false
            // A local-only store still records today's timeline, which beats refusing
            // to launch.
            return try ModelContainer(
                for: schema,
                configurations: [
                    ModelConfiguration(schema: timelineSchema, cloudKitDatabase: .none),
                    cacheConfiguration,
                ]
            )
        }
        #endif
    }

    /// Whether this process may mirror the timeline to its private CloudKit container.
    ///
    /// Core Data aborts the process (`SIGTRAP` on `com.apple.coredata.cloudkit.queue`)
    /// rather than throwing when SwiftData enables CloudKit without the iCloud
    /// container entitlement, so the decision has to be made up front. The `SecTask`
    /// entitlement APIs are not imported into Swift on iOS, which leaves reading the
    /// embedded provisioning profile.
    ///
    /// Locally signed builds embed a profile that can be inspected — a wildcard
    /// development profile, for instance, carries no iCloud identifiers. App Store
    /// builds embed no profile at all and are signed by Apple straight from the
    /// project's entitlements, so a missing profile means "trust the entitlements".
    static func allowsCloudKitContainer() -> Bool {
        guard let entitlements = embeddedProvisioningEntitlements() else { return true }
        let containers = entitlements["com.apple.developer.icloud-container-identifiers"] as? [String]
        return containers?.contains(cloudKitContainerIdentifier) ?? false
    }

    /// Entitlements from the bundle's `embedded.mobileprovision`.
    ///
    /// - Returns: The entitlements dictionary, or `nil` when the bundle carries no
    ///   provisioning profile or it cannot be read.
    private static func embeddedProvisioningEntitlements() -> [String: Any]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let xml = provisioningProfilePlistData(in: data),
              let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any]
        else {
            return nil
        }
        return plist["Entitlements"] as? [String: Any]
    }

    /// Extracts the XML plist payload from a CMS-wrapped `.mobileprovision` file.
    private static func provisioningProfilePlistData(in data: Data) -> Data? {
        let startMarker = Data("<plist".utf8)
        let endMarker = Data("</plist>".utf8)
        guard let start = data.range(of: startMarker),
              let end = data.range(of: endMarker, in: start.lowerBound..<data.endIndex)
        else {
            return nil
        }
        return Data(data[start.lowerBound..<end.upperBound])
    }

}

/// Process-lifetime owners; rendering or rotating a view cannot create capture or upload workers.
@MainActor
private final class MovesRuntime: ObservableObject {
    let container: ModelContainer
    let undoController = AppUndoController()
    let captureManager: MovesLocationCaptureManager
    let watchRouteInbox: WatchRouteInbox
    let healthWorkoutRouteAutoImporter: HealthWorkoutRouteAutoImportManager
    let cloudDataPresencePublisher: MovesCloudDataPresencePublisher
    let locationServiceSyncManager: LocationServiceSyncManager
    let photoLibraryController: PhotoLibraryController
    let webhookSyncManager: WebhookSyncManager
    let calendarSync: MovesCalendarSync
    let importQueue: DurableImportQueue
    let healthSummaryStore = HealthSummaryStore()
    let healthTimelineSync: HealthTimelineSync
    init(container: ModelContainer) {
        let started = ContinuousClock.now
        defer { LaunchLog.finished("Runtime init", startedAt: started) }
        self.container = container
        healthTimelineSync = HealthTimelineSync(container: container, summaryStore: healthSummaryStore)
        captureManager = MovesLocationCaptureManager(modelContainer: container)
        watchRouteInbox = WatchRouteInbox(modelContainer: container)
        healthWorkoutRouteAutoImporter = HealthWorkoutRouteAutoImportManager(modelContainer: container)
        cloudDataPresencePublisher = MovesCloudDataPresencePublisher(modelContainer: container)
        locationServiceSyncManager = LocationServiceSyncManager(modelContainer: container)
        photoLibraryController = PhotoLibraryController(modelContainer: container)
        photoLibraryController.ingestFixes = { [captureManager] fixes in
            await captureManager.ingestPhotoFixes(fixes)
        }
        webhookSyncManager = WebhookSyncManager(modelContainer: container)
        calendarSync = MovesCalendarSync(container: container)
        importQueue = DurableImportQueue(container: container)
        MovesIntentRuntime.shared.configure(modelContainer: container, captureManager: captureManager)
        MovesAppShortcuts.updateAppShortcutParameters()
        if !ProcessInfo.processInfo.isRunningUnitTests {
            Task(priority: .utility) { await DiagnosticsLog.shared.start() }
            MemoryRelief.start()
            TimelineSchemaUpgrader.runIfNeeded(container: container)
            TimelineSchemaUpgrader.removeRejectedPhotoStaysIfAny(container: container)
            // Takes what was retired before this launch; rows this launch retires wait
            // for the next one.
            TimelineSchemaUpgrader.purgeRetiredRowsIfAny(container: container)
            // iOS relaunches the app in the background for a location event, with no scene
            // ever becoming active. Recording must start here too, or a relaunch after the
            // app was ended only handles that one event and then goes quiet.
            Task { [captureManager] in
                await TimelineSchemaUpgrader.waitUntilFinished()
                await captureManager.start()
            }
        }
    }
}

/// Workers exist only after the authoritative store opens; a failed launch never creates a replacement history.
private struct MovesRunningContent: View {
    @Environment(\.scenePhase) private var scenePhase
    private let sharedModelContainer: ModelContainer
    @State private var isUpgradingTimeline: Bool
    @ObservedObject private var undoController: AppUndoController
    @ObservedObject private var captureManager: MovesLocationCaptureManager
    @ObservedObject private var watchRouteInbox: WatchRouteInbox
    @ObservedObject private var healthWorkoutRouteAutoImporter: HealthWorkoutRouteAutoImportManager
    @ObservedObject private var cloudDataPresencePublisher: MovesCloudDataPresencePublisher
    @ObservedObject private var locationServiceSyncManager: LocationServiceSyncManager
    @ObservedObject private var photoLibraryController: PhotoLibraryController
    @ObservedObject private var webhookSyncManager: WebhookSyncManager
    @ObservedObject private var importQueue: DurableImportQueue
    @ObservedObject private var calendarSync: MovesCalendarSync
    private let healthSummaryStore: HealthSummaryStore
    private let healthTimelineSync: HealthTimelineSync
    /// Whether the scene has been in front of the person since this process started.
    ///
    /// iOS starts the app in the background when the person leaves a stop, with nobody
    /// looking. Building the timeline, its map, and its queries on each of those starts
    /// cost seconds of processor time and the map's memory, so the views wait until the
    /// scene first comes forward. Capture does not need them: `MovesRuntime` starts it.
    @State private var hasComeForward = false
    /// The work a return to the app starts runs once per return, not again each time
    /// Control Center or a notification banner briefly takes the scene's focus.
    @State private var owesReturnWork = true
    #if DEBUG && targetEnvironment(simulator)
    /// The simulator cannot start an app in the background. Launched with
    /// `SIMCTL_CHILD_MOVES_START_UNSEEN=1`, the first time in front counts as that start:
    /// nothing is built until the scene has gone to the background and come forward again.
    @State private var pretendsUnseenStart = ProcessInfo.processInfo.environment["MOVES_START_UNSEEN"] == "1"
    #endif

    /// The scene's phase as the timeline's views see it.
    private var timelinePhase: ScenePhase {
        #if DEBUG && targetEnvironment(simulator)
        if pretendsUnseenStart { return .background }
        #endif
        return scenePhase
    }

    init(runtime: MovesRuntime) {
        sharedModelContainer = runtime.container
        healthSummaryStore = runtime.healthSummaryStore
        healthTimelineSync = runtime.healthTimelineSync
        _captureManager = ObservedObject(wrappedValue: runtime.captureManager)
        _watchRouteInbox = ObservedObject(wrappedValue: runtime.watchRouteInbox)
        _healthWorkoutRouteAutoImporter = ObservedObject(wrappedValue: runtime.healthWorkoutRouteAutoImporter)
        _cloudDataPresencePublisher = ObservedObject(wrappedValue: runtime.cloudDataPresencePublisher)
        _locationServiceSyncManager = ObservedObject(wrappedValue: runtime.locationServiceSyncManager)
        _photoLibraryController = ObservedObject(wrappedValue: runtime.photoLibraryController)
        _webhookSyncManager = ObservedObject(wrappedValue: runtime.webhookSyncManager)
        _calendarSync = ObservedObject(wrappedValue: runtime.calendarSync)
        _importQueue = ObservedObject(wrappedValue: runtime.importQueue)
        _undoController = ObservedObject(wrappedValue: runtime.undoController)
        _isUpgradingTimeline = State(initialValue: TimelineSchemaUpgrader.isRunning)
    }

    var body: some View {
        Group {
            if isUpgradingTimeline {
                // The upgrade deletes duplicate rows, and a view reading a row deleted on
                // another context aborts the process, so no timeline views exist until it ends.
                TimelineUpgradeView()
                    .onAppear { LaunchLog.mark("Upgrade screen shown") }
                    .task {
                        await TimelineSchemaUpgrader.waitUntilFinished()
                        isUpgradingTimeline = false
                    }
            } else if !SceneForeground.showsTimeline(hasComeForward: hasComeForward, phase: timelinePhase) {
                LaunchPlaceholderView()
                    .onAppear { LaunchLog.mark("Started in the background: timeline waits") }
                    .onOpenURL { url in
                        PendingDeepLink.url = url
                        hasComeForward = true
                    }
            } else {
                MovesRootView()
                    .environmentObject(captureManager)
                    .environmentObject(undoController)
                    .environmentObject(healthWorkoutRouteAutoImporter)
                    .environmentObject(cloudDataPresencePublisher)
                    .environmentObject(locationServiceSyncManager)
                    .environmentObject(photoLibraryController)
                    .environmentObject(webhookSyncManager)
                    .environmentObject(calendarSync)
                    .environmentObject(importQueue)
                    .environmentObject(healthSummaryStore)
                    .onAppear { LaunchLog.mark("Timeline shown") }
            }
        }
        .modelContainer(sharedModelContainer)
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            #if DEBUG && targetEnvironment(simulator)
            if pretendsUnseenStart {
                if newPhase == .background { pretendsUnseenStart = false }
                return
            }
            #endif
            if newPhase != .background { hasComeForward = true }
        }
        .onChange(of: scenePhase) { _, newPhase in
            MemoryRelief.sceneChanged(isBackground: newPhase == .background, isActive: newPhase == .active)
            importQueue.sceneChanged(newPhase)
            photoLibraryController.sceneChanged(isActive: newPhase == .active)
            // Leaving and returning are when the log is most worth having on disk.
            if newPhase != .inactive {
                Task(priority: .utility) { await DiagnosticsLog.shared.export() }
            }
            if newPhase == .background {
                owesReturnWork = true
                Task(priority: .utility) { await PlaceGeocodeBackfill.stopForegroundTrickle() }
                MapTileBackgroundTask.schedule()
                ICloudSyncBackgroundTask.schedule()
            }
            if newPhase == .active, owesReturnWork {
                owesReturnWork = false
                DailyTimelineBackup.ensureScheduled()
                ShareMapAggregateBackgroundTask.scheduleNextRun()
                PlaceGeocodeBackfill.scheduleNextRun()
                Task {
                    await TimelineSchemaUpgrader.waitUntilFinished()
                    await LaunchLog.measure("Active: capture start") { await captureManager.start() }
                    await LaunchLog.measure("Active: historical backfill") { await captureManager.refreshHistoricalBackfill() }
                    healthWorkoutRouteAutoImporter.refreshInterruptedHistoricalImportState()
                    await LaunchLog.measure("Active: workout routes") { await healthWorkoutRouteAutoImporter.startIfNeeded() }
                    await LaunchLog.measure("Active: iCloud status") { await cloudDataPresencePublisher.publishNow() }
                    await LaunchLog.measure("Active: location sync") { await locationServiceSyncManager.syncNewSamplesIfEnabled() }
                    await LaunchLog.measure("Active: photos") { await photoLibraryController.handleSceneBecameActive() }
                    await LaunchLog.measure("Active: webhook") { await webhookSyncManager.syncNewItemsIfEnabled() }
                    calendarSync.schedule()
                }
                // Reads Health on its own task, after any timeline upgrade.
                healthTimelineSync.sceneBecameActive()
                Task(priority: .utility) {
                    await LaunchLog.measure("Active: map aggregates") {
                        await ShareMapAggregateBuilder.refreshRecent(in: sharedModelContainer)
                    }
                }
                Task(priority: .utility) {
                    await TimelineSchemaUpgrader.waitUntilFinished()
                    await LaunchLog.measure("Active: geocode trickle") {
                        await PlaceGeocodeBackfill.runForegroundTrickle(in: sharedModelContainer)
                    }
                }
            }
        }
    }
}

/// Keeps a pending maintenance request across scene changes and process restarts.
struct BackgroundProcessingSchedule: Sendable {
    let identifier: String
    var earliestBeginDate: Date?
    var requiresExternalPower = false
    var requiresNetworkConnectivity = false

    @MainActor private static var beingScheduled: Set<String> = []
    private static let log = Logger(subsystem: MovesAppIdentity.bundleIdentifier, category: "BackgroundTasks")

    @discardableResult
    func ensureScheduled(when isEnabled: @escaping @MainActor () -> Bool = { true }) -> Task<Void, Never> {
        Task { @MainActor in
            guard !ProcessInfo.processInfo.isRunningUnitTests, isEnabled(),
                  Self.beingScheduled.insert(identifier).inserted
            else { return }
            defer { Self.beingScheduled.remove(identifier) }
            let scheduler = BGTaskScheduler.shared
            let pending = await scheduler.pendingTaskRequests()
            guard isEnabled(), let request = requestToSubmit(given: pending) else { return }
            do {
                try scheduler.submit(request)
            } catch {
                Self.log.debug("Could not schedule \(identifier, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func requestToSubmit(given pending: [BGTaskRequest]) -> BGProcessingTaskRequest? {
        let existing = pending.first { $0.identifier == identifier } as? BGProcessingTaskRequest
        if let existing, existing.requiresExternalPower == requiresExternalPower,
           existing.requiresNetworkConnectivity == requiresNetworkConnectivity {
            return nil
        }

        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresExternalPower = requiresExternalPower
        request.requiresNetworkConnectivity = requiresNetworkConnectivity
        // When upgrading an existing request's constraints, preserve its place in time.
        request.earliestBeginDate = existing == nil ? earliestBeginDate : existing?.earliestBeginDate
        return request
    }
}

/// When the timeline's views are built.
enum SceneForeground {
    /// The views exist once the scene has been anywhere but the background, and stay.
    static func showsTimeline(hasComeForward: Bool, phase: ScenePhase) -> Bool {
        hasComeForward || phase != .background
    }
}

/// A link that arrived before the timeline's views existed. The root view takes it when
/// it appears.
@MainActor
enum PendingDeepLink {
    static var url: URL?
}

/// Stands in for the timeline in a process iOS started in the background. It repeats the
/// launch screen, so opening Moves then looks like any other launch.
private struct LaunchPlaceholderView: View {
    var body: some View {
        Color.accentColor
            .ignoresSafeArea()
            .overlay { Image("LaunchLogo") }
            .accessibilityHidden(true)
    }
}

/// Shown only while a one-time upgrade deletes or rewrites history the timeline would read.
private struct TimelineUpgradeView: View {
    @ObservedObject private var progress = TimelineUpgradeProgress.shared
    /// Most launches only clear a few rows the rebuild set aside, which takes a few
    /// hundredths of a second. The screen stays blank for that long instead of flashing.
    @State private var isShown = false

    var body: some View {
        content
            .opacity(isShown ? 1 : 0)
            .task {
                try? await Task.sleep(for: .milliseconds(400))
                withAnimation(.easeIn(duration: 0.15)) { isShown = true }
            }
    }

    private var content: some View {
        VStack(spacing: 12) {
            Text("Updating your timeline")
                .font(.headline)
            Text(progress.stepTitle ?? String(localized: "Almost done"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            ProgressView(value: progress.fractionCompleted)
                .frame(maxWidth: 240)
                .padding(.top, 4)
                .animation(.default, value: progress.fractionCompleted)
                .accessibilityLabel(Text("Updating your timeline"))
            // Always there, so the lines above stay put when a step starts counting.
            Text(progress.stepDetail ?? " ")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityHidden(progress.stepDetail == nil)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension ProcessInfo {
    var isRunningUnitTests: Bool {
        environment["XCTestConfigurationFilePath"] != nil
    }
}

extension ModelContainer {
    /// The configuration that holds the timeline, never the map cache beside it.
    /// `configurations` is a set, so `.first` is the cache store on some launches and the
    /// timeline store on others. Anything keyed by "which store is this" must use this instead:
    /// the map tile pyramid keyed itself on `.first` and was wiped and rebuilt from scratch on
    /// every launch that drew the other one (Dec 3, 2026).
    var timelineConfiguration: ModelConfiguration? {
        let sorted = configurations.sorted { $0.url.path < $1.url.path }
        return sorted.first { configuration in
            configuration.schema?.entities.contains { $0.name == "DayTimeline" } ?? false
        } ?? sorted.first
    }
}
