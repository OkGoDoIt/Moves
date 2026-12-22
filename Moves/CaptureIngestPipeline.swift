import CoreLocation
import Foundation
import UIKit

/// Keeps the process running while capture still has something to write.
///
/// A flush starts a write that runs a moment later on the main actor. Without an
/// assertion, iOS can suspend the app between the two, and a suspended app that is
/// then ended loses the fixes it was holding.
struct CaptureBackgroundTime {
    var begin: @MainActor (_ name: String, _ expired: @escaping @MainActor () -> Void) -> Int?
    var end: @MainActor (_ identifier: Int) -> Void

    static let application = CaptureBackgroundTime(
        begin: { name, expired in
            let identifier = UIApplication.shared.beginBackgroundTask(withName: name) {
                MainActor.assumeIsolated { expired() }
            }
            return identifier == .invalid ? nil : identifier.rawValue
        },
        end: { identifier in
            UIApplication.shared.endBackgroundTask(UIBackgroundTaskIdentifier(rawValue: identifier))
        }
    )

    static let unavailable = CaptureBackgroundTime(begin: { _, _ in nil }, end: { _ in })
}

/// A thread for the tasks that write what capture collected.
///
/// A task that waited for anything, even one on the main actor, passes through one of
/// Swift's few shared worker threads before it goes on. When something blocks those, it
/// never goes on, whatever ended its wait (measured on iOS 27: a main-actor task resumed
/// only when the blocked threads came free). Started with this as its preferred executor,
/// it passes through this queue instead.
///
/// For capture's own long tasks only. An unstructured `Task` started inside one does not
/// inherit it, so a lookup that blocks its thread cannot block this one.
final class CaptureExecutor: TaskExecutor {
    static let shared = CaptureExecutor()

    private let queue = DispatchQueue(label: "Moves.Capture", qos: .userInitiated)

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        let executor = asUnownedTaskExecutor()
        queue.async { job.runSynchronously(on: executor) }
    }
}

/// Waits for an answer that depends on something outside the app (the network, Core
/// Motion's history) for a limited time, so one answer that never comes cannot hold up
/// everything queued behind it.
///
/// The limit runs on a queue of its own and the caller never leaves its actor to start the
/// wait, because `Task.sleep` and plain async functions need one of Swift's few shared
/// worker threads: rebuilds stood still for up to 25 minutes while those were blocked
/// (Dec 13 and 17, 2026). For the limit to hold then, the calling task has to run on
/// `CaptureExecutor`; any other goes on only once a worker thread is free.
enum BoundedWait {
    private static let clock = DispatchQueue(label: "Moves.BoundedWait", qos: .userInitiated)

    static func run<Value>(
        seconds: TimeInterval,
        fallback: Value,
        isolation: isolated (any Actor)? = #isolation,
        _ operation: @escaping () async -> Value
    ) async -> Value {
        await answer(seconds: seconds, fallback: fallback) { finish in
            Task { finish(await operation()) }
        }
    }

    /// For questions answered through a callback: `ask` runs at once, on the caller's
    /// actor, and the first call of the closure it is given ends the wait.
    static func answer<Value>(
        seconds: TimeInterval,
        fallback: Value,
        isolation: isolated (any Actor)? = #isolation,
        _ ask: (@escaping (Value) -> Void) -> Void
    ) async -> Value {
        let gate = Gate<Value>()
        return await withCheckedContinuation { continuation in
            gate.open(continuation)
            let limit = DispatchWorkItem { gate.finish(fallback) }
            // The wall clock keeps counting while iOS has the app suspended.
            clock.asyncAfter(wallDeadline: .now() + seconds, execute: limit)
            ask { value in
                limit.cancel()
                gate.finish(value)
            }
        }
    }

    /// Resumes its continuation once, with whichever answer arrives first.
    private final class Gate<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Value, Never>?

        func open(_ continuation: CheckedContinuation<Value, Never>) {
            lock.lock()
            self.continuation = continuation
            lock.unlock()
        }

        func finish(_ value: Value) {
            lock.lock()
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume(returning: value)
        }
    }
}

/// A timer on the main queue, for what capture must do on time: rest the GPS once a trip has
/// ended, end a burst, write the heartbeat. A sleeping `Task` needs one of Swift's shared
/// worker threads to wake up, and while something blocked those the settle check stopped too
/// and the GPS stayed on. Ends when it is cancelled or let go.
@MainActor
final class CaptureTimer {
    private let source: DispatchSourceTimer

    /// - Parameter every: Repeats at this interval after the first time; nil fires once.
    init(after seconds: TimeInterval, every interval: TimeInterval? = nil, _ fire: @escaping @MainActor () -> Void) {
        source = DispatchSource.makeTimerSource(queue: .main)
        // The wall clock keeps counting while iOS has the app suspended.
        source.schedule(
            wallDeadline: .now() + max(seconds, 0),
            repeating: interval.map { .milliseconds(Int($0 * 1_000)) } ?? .never,
            leeway: .milliseconds(Int(min(max(seconds, 0) * 50, 1_000)))
        )
        source.setEventHandler { MainActor.assumeIsolated { fire() } }
        source.activate()
    }

    func cancel() { source.cancel() }

    deinit { source.cancel() }
}

/// Notices when Swift's shared worker threads stop taking work, and says so in the log.
///
/// Everything the app does off the main thread then stands still while callbacks keep
/// arriving, which is hard to tell from a slow job. The heartbeat timer calls `check`.
@MainActor
final class WorkerThreadWatch {
    private let log = MovesLogger(category: "Capture")
    private var askedAt: ContinuousClock.Instant?
    private var unansweredChecks = 0

    /// How long the worker threads have been silent, once that is more than a slow moment.
    var isSilent: Bool { unansweredChecks >= 2 }

    func check(doing status: @autoclosure () -> String) {
        guard let askedAt else {
            self.askedAt = .now
            Task.detached { [weak self] in await self?.answered() }
            return
        }
        unansweredChecks += 1
        // Two checks in a row, so a question asked just before iOS suspended the app is
        // not mistaken for one nobody took.
        if unansweredChecks == 2 {
            let seconds = Int((ContinuousClock.now - askedAt) / .seconds(1))
            log.error("Worker threads have not answered for \(seconds) s; capture: \(status(), privacy: .public)")
        }
    }

    private func answered() {
        if isSilent, let askedAt {
            let seconds = Int((ContinuousClock.now - askedAt) / .seconds(1))
            log.notice("Worker threads answered again after \(seconds) s")
        }
        askedAt = nil
        unansweredChecks = 0
    }
}

/// Hands fixes, visits, and rebuilds to the assembler one at a time, in the order capture
/// produced them, so a visit or a rebuild never runs ahead of the fixes before it.
///
/// Enqueueing never waits: the work runs on its own task, one job after another.
/// Adjacent writes from the same source are combined, and a rebuild that another queued
/// or running rebuild already covers is dropped.
///
/// The order holds while jobs keep moving. A job that runs longer than `stallAllowance`
/// (a place lookup with no network, a rebuild iOS suspended part-way) no longer holds
/// fixes back: they are written past it, because a fix lost when the process ends cannot
/// be recorded again.
@MainActor
final class CaptureIngestPipeline {
    enum Job {
        case store([CLLocation], source: LocationSampleSource)
        case visit(CLVisit)
        case rebuild(CaptureRebuildScope)
        /// Anything else that has to happen in order with the writes around it.
        case run(String, @MainActor () async -> Void)

        var logName: String {
            switch self {
            case .store(let locations, let source): return "store \(locations.count) \(source.rawValue)"
            case .visit: return "visit"
            case .rebuild(let scope): return "rebuild \(scope)"
            case .run(let name, _): return name
            }
        }
    }

    private static let log = MovesLogger(category: "Capture")

    private let assembler: TimelineAssembler
    private let backgroundTime: CaptureBackgroundTime
    /// How long a job may run before the fixes waiting behind it are written past it.
    private let stallAllowance: TimeInterval
    private var queue: [Job] = []
    private var running: Job?
    private var runningSince: ContinuousClock.Instant?
    /// Fixes were written past the running job, so it has not seen everything in the store.
    private var wroteFixesPastRunningJob = false
    private var consumer: Task<Void, Never>?
    /// Waits on the main queue, so it still fires when Swift's worker threads are blocked.
    private var stallCheck: DispatchWorkItem?
    private var backgroundTask: Int?
    private var drainWaiters: [CheckedContinuation<Void, Never>] = []
    /// Rebuild requests dropped because another rebuild already covered them. For tests and logs.
    private(set) var coalescedRebuilds = 0
    /// Fixes written past a job that was taking too long. For tests and logs.
    private(set) var fixesWrittenPastStalls = 0

    init(
        assembler: TimelineAssembler,
        backgroundTime: CaptureBackgroundTime = .application,
        stallAllowance: TimeInterval = 4
    ) {
        self.assembler = assembler
        self.backgroundTime = backgroundTime
        self.stallAllowance = stallAllowance
    }

    var isIdle: Bool { consumer == nil }
    var queuedCount: Int { queue.count }

    /// What the pipeline is doing, for the capture heartbeat.
    var statusDescription: String {
        guard let running, let runningSince else { return "idle" }
        let seconds = Int((ContinuousClock.now - runningSince) / .seconds(1))
        return "\(running.logName) for \(seconds) s, \(queue.count) waiting"
    }

    func store(_ locations: [CLLocation], source: LocationSampleSource) {
        guard !locations.isEmpty else { return }
        if isStalled {
            // A fix is the one thing that cannot be had again later. It does not wait
            // behind a place lookup or a rebuild that has stopped making progress.
            writeFixesPastRunningJob(adding: locations, source: source)
            return
        }
        enqueue(.store(locations, source: source))
        watchForStall()
    }

    private var isStalled: Bool {
        guard running != nil, let runningSince else { return false }
        return ContinuousClock.now - runningSince >= .seconds(stallAllowance)
    }

    private func writeFixesPastRunningJob(adding locations: [CLLocation] = [], source: LocationSampleSource? = nil) {
        var written = writeQueuedFixesBeforeTermination()
        if let source, !locations.isEmpty {
            assembler.storeImmediately(locations, source: source)
            written += locations.count
        }
        guard written > 0 else { return }
        wroteFixesPastRunningJob = true
        fixesWrittenPastStalls += written
        Self.log.notice(
            "Wrote \(written) fixes past a slow job: \(self.statusDescription, privacy: .public)"
        )
    }

    func visit(_ visit: CLVisit) {
        enqueue(.visit(visit))
    }

    func rebuild(_ scope: CaptureRebuildScope) {
        enqueue(.rebuild(scope))
    }

    func run(_ name: String, _ work: @escaping @MainActor () async -> Void) {
        enqueue(.run(name, work))
    }

    /// Returns once everything queued so far, and anything queued meanwhile, has run.
    func drain() async {
        guard consumer != nil else { return }
        await withCheckedContinuation { continuation in
            drainWaiters.append(continuation)
        }
    }

    /// The app is about to end and nothing async will run again. Writes the queued fixes
    /// now, on this thread. Visits and rebuilds wait for the next launch, which rebuilds.
    func writeQueuedFixesBeforeTermination() -> Int {
        var written = 0
        var kept: [Job] = []
        for job in queue {
            if case .store(let locations, let source) = job {
                assembler.storeImmediately(locations, source: source)
                written += locations.count
            } else {
                kept.append(job)
            }
        }
        queue = kept
        if written > 0, running != nil { wroteFixesPastRunningJob = true }
        return written
    }

    private func enqueue(_ job: Job) {
        switch job {
        case .store(let locations, let source):
            if case .store(let queued, let queuedSource)? = queue.last, queuedSource == source {
                queue[queue.count - 1] = .store(queued + locations, source: source)
                return
            }
        case .rebuild(let scope):
            if case .rebuild(let queued)? = queue.last {
                queue[queue.count - 1] = .rebuild(queued.merged(with: scope))
                coalescedRebuilds += 1
                return
            }
            // With nothing waiting behind a running rebuild, and nothing written past it,
            // no fix has arrived since it read its inputs.
            if queue.isEmpty, !wroteFixesPastRunningJob,
               case .rebuild(let current)? = running, current.covers(scope) {
                coalescedRebuilds += 1
                Self.log.debug("Rebuild \(scope, privacy: .public) already running")
                return
            }
        case .visit, .run:
            break
        }

        queue.append(job)
        if backgroundTask == nil {
            backgroundTask = backgroundTime.begin("Moves capture write") { [weak self] in
                self?.backgroundTimeExpired()
            }
        }
        if consumer == nil {
            consumer = Task(executorPreference: CaptureExecutor.shared) { @MainActor [weak self] in
                await self?.consume()
            }
        }
    }

    private func consume() async {
        while !queue.isEmpty {
            let job = queue.removeFirst()
            let started = ContinuousClock.now
            running = job
            runningSince = started
            wroteFixesPastRunningJob = false
            let fixesAreWaiting = queue.contains { job in
                if case .store = job { return true }
                return false
            }
            if fixesAreWaiting {
                watchForStall()
            }
            await perform(job)
            stallCheck?.cancel()
            stallCheck = nil
            running = nil
            runningSince = nil
            let seconds = (ContinuousClock.now - started) / .seconds(1)
            if seconds >= stallAllowance {
                Self.log.notice("Capture job \(job.logName, privacy: .public) took \(Int(seconds)) s")
            }
        }
        // Same actor turn as the empty check above: nothing can be enqueued in between.
        consumer = nil
        endBackgroundTime()
        let waiters = drainWaiters
        drainWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    /// A timer is only needed when an unfinished job is holding recorded fixes back.
    private func watchForStall() {
        guard stallCheck == nil, let runningSince else { return }
        let left = stallAllowance - (ContinuousClock.now - runningSince) / .seconds(1)
        let check = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.writeFixesPastRunningJob() }
        }
        stallCheck = check
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(left, 0), execute: check)
    }

    private func backgroundTimeExpired() {
        let count = writeQueuedFixesBeforeTermination()
        if count > 0 {
            Self.log.notice("Background time expired with \(count) queued fixes; flushed before suspension")
        }
        endBackgroundTime()
    }

    private func perform(_ job: Job) async {
        switch job {
        case .store(let locations, let source):
            await assembler.ingestLocations(locations, source: source, reconcile: false)
        case .visit(let visit):
            await assembler.ingestVisit(visit)
        case .rebuild(let scope):
            await assembler.reconcile(scope)
        case .run(_, let work):
            await work()
        }
    }

    private func endBackgroundTime() {
        guard let backgroundTask else { return }
        self.backgroundTask = nil
        backgroundTime.end(backgroundTask)
    }
}
