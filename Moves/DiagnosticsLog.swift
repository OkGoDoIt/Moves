import Foundation
import OSLog

/// The app's own log lines in a small rolling file in the App Group container.
///
/// A build under test can be read back from a Mac (`devicectl device copy from`) without a
/// sysdiagnose. `MovesLogger` hands every line here as it is logged, so a process iOS ends
/// without warning still leaves everything it logged.
///
/// Never fill this file from `OSLogStore`. iOS has no index for one app's lines, so each read
/// goes through the whole phone's log: 2.5 GB and about five seconds of processor time, by a
/// helper process billed to Moves. Up to build 110 that ran 5 and 30 seconds into every start
/// and every five minutes of a trip, 80 to 100 GB a day.
final class DiagnosticsLog: @unchecked Sendable {
    static let shared = DiagnosticsLog(
        directory: ProcessInfo.processInfo.isRunningUnitTests ? nil : directoryURL
    )

    static var directoryURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: MovesAppIdentity.appGroupIdentifier)?
            .appendingPathComponent("Library/Caches/Diagnostics", isDirectory: true)
    }

    /// Nil keeps nothing.
    private let directory: URL?
    /// The file rolls over to `moves.1.log` at this size, so at most two files exist.
    private let maximumBytes: Int
    private let queue = DispatchQueue(label: "Moves.DiagnosticsLog", qos: .utility)

    // Touched only on `queue`.
    private var handle: FileHandle?
    private var size = 0
    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS Z"
        return formatter
    }()

    /// The first line a process writes marks its launch.
    init(directory: URL?, maximumBytes: Int = 2_000_000) {
        self.directory = directory
        self.maximumBytes = maximumBytes
        guard directory != nil else { return }
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        write("---- launch, version \(version) build \(build) ----", at: .now)
    }

    func record(_ message: String, level: String, category: String, at date: Date = .now) {
        write("[\(category)] \(level): \(message)", at: date)
    }

    /// Waits until every line recorded so far is in the file.
    func flush() {
        queue.sync {}
    }

    private func write(_ line: String, at date: Date) {
        guard directory != nil else { return }
        queue.async { [self] in
            append(Data("\(formatter.string(from: date)) \(line)\n".utf8))
        }
    }

    private func append(_ data: Data) {
        if size > maximumBytes { rollOver() }
        if handle == nil { openFile() }
        guard let handle, (try? handle.write(contentsOf: data)) != nil else {
            // Opened again for the next line.
            self.handle = nil
            return
        }
        size += data.count
    }

    private func openFile() {
        guard let directory else { return }
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("moves.log")
        if !fileManager.fileExists(atPath: file.path) {
            fileManager.createFile(atPath: file.path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: file)
        size = Int((try? handle?.seekToEnd()) ?? 0)
        if size > maximumBytes {
            rollOver()
            openFile()
        }
    }

    private func rollOver() {
        guard let directory else { return }
        try? handle?.close()
        handle = nil
        size = 0
        let file = directory.appendingPathComponent("moves.log")
        let previous = directory.appendingPathComponent("moves.1.log")
        try? FileManager.default.removeItem(at: previous)
        do {
            try FileManager.default.moveItem(at: file, to: previous)
        } catch {
            // A file that cannot be moved must not grow without end.
            try? FileManager.default.removeItem(at: file)
        }
    }
}

/// Logs to the system log and to `DiagnosticsLog`, with `Logger`'s call syntax.
///
/// Use it instead of `Logger` for every line in the app: `Logger` lines do not reach the file.
struct MovesLogger: Sendable {
    private let system: Logger
    private let osLog: OSLog
    private let category: String
    private let file: DiagnosticsLog

    init(category: String, file: DiagnosticsLog = .shared) {
        osLog = OSLog(subsystem: MovesAppIdentity.bundleIdentifier, category: category)
        system = Logger(osLog)
        self.category = category
        self.file = file
    }

    /// Only for someone watching the system log; never kept in the file.
    func debug(_ message: @autoclosure () -> MovesLogMessage) {
        guard osLog.isEnabled(type: .debug) else { return }
        let text = message().text
        system.debug("\(text, privacy: .public)")
    }

    func info(_ message: MovesLogMessage) { log(message, .info, "info") }
    func notice(_ message: MovesLogMessage) { log(message, .default, "notice") }
    func error(_ message: MovesLogMessage) { log(message, .error, "error") }

    private func log(_ message: MovesLogMessage, _ type: OSLogType, _ level: String) {
        system.log(level: type, "\(message.text, privacy: .public)")
        file.record(message.text, level: level, category: category)
    }
}

enum MovesLogPrivacy {
    /// Numbers and Booleans are shown, anything else is hidden, as in the system log.
    case automatic
    case `public`
    case `private`
}

enum MovesLogNumberFormat {
    case fixed(precision: Int)
}

/// A log line whose private values are already replaced, so none can reach the file.
struct MovesLogMessage: ExpressibleByStringInterpolation {
    let text: String

    init(stringLiteral value: String) { text = value }
    init(stringInterpolation: StringInterpolation) { text = stringInterpolation.text }

    struct StringInterpolation: StringInterpolationProtocol {
        fileprivate var text = ""

        init(literalCapacity: Int, interpolationCount: Int) {
            text.reserveCapacity(literalCapacity + interpolationCount * 8)
        }

        mutating func appendLiteral(_ literal: String) { text += literal }

        mutating func appendInterpolation<Value>(_ value: Value, privacy: MovesLogPrivacy = .automatic) {
            let isShown = switch privacy {
            case .automatic: value is any Numeric || value is Bool
            case .public: true
            case .private: false
            }
            text += isShown ? String(describing: value) : "<private>"
        }

        mutating func appendInterpolation<Value: BinaryFloatingPoint>(
            _ value: Value,
            format: MovesLogNumberFormat,
            privacy: MovesLogPrivacy = .automatic
        ) {
            guard privacy != .private else {
                text += "<private>"
                return
            }
            switch format {
            case .fixed(let precision):
                text += String(format: "%.\(precision)f", Double(value))
            }
        }
    }
}
