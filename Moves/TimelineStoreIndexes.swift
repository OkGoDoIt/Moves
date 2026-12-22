import Foundation
import SQLite3

/// Adds the database indexes that lookups by time, key, and id need to a store made before
/// the models declared them.
///
/// SwiftData builds the indexes named in `#Index` only when it creates or migrates a store.
/// Declaring one does not count as a schema change, so an existing store is not migrated
/// for it and goes without. Without them every lookup reads its whole table: storing one
/// fix read all 194,000 of them twice, 255 photo locations took 28 seconds, and each of
/// those ran on the main thread (Dec 19, 2026).
///
/// The names and columns here are the ones SwiftData gives a new store, so both kinds of
/// store end up the same; `StoreResilienceTests` holds the two lists together. An index
/// holds no data of its own, and the sync mirror and change history never see it.
enum TimelineStoreIndexes {
    struct Index: Hashable {
        let entity: String
        let property: String

        var table: String { "Z\(entity.uppercased())" }
        var column: String { "Z\(property.uppercased())" }
        var name: String { "Z_\(entity)_SwiftDataIndexOnBinary\(property)" }
        var sql: String { "CREATE INDEX IF NOT EXISTS \(name) ON \(table) (\(column) COLLATE BINARY ASC)" }
    }

    /// Every `#Index` in the timeline models.
    static let all: [Index] = [
        Index(entity: "LocationSample", property: "timestamp"),
        Index(entity: "LocationSample", property: "dedupeKey"),
        Index(entity: "VisitPlace", property: "arrivalDate"),
        Index(entity: "VisitPlace", property: "id"),
        Index(entity: "MoveSegment", property: "startDate"),
        Index(entity: "MoveSegment", property: "dedupeKey"),
        Index(entity: "MoveSegment", property: "id"),
        Index(entity: "DayTimeline", property: "dayKey"),
        Index(entity: "DayTimeline", property: "dayStart"),
        Index(entity: "PhotoAttachment", property: "capturedAt"),
        Index(entity: "PhotoAttachment", property: "assetLocalIdentifier"),
    ]

    /// Adds the missing indexes to the store at `url` and returns how many it built. Run
    /// before the store's container opens. A launch with nothing to add reads one small
    /// table. Each index is its own write, so a launch cut short leaves the rest for the
    /// next one. A failure costs speed, not data, so it is logged and the store opens.
    @discardableResult
    static func addMissing(at url: URL) -> Int {
        guard FileManager.default.fileExists(atPath: url.path) else { return 0 }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db = handle
        else {
            sqlite3_close(handle)
            LaunchLog.logger.error("Could not open the store to add its indexes")
            return 0
        }
        defer { sqlite3_close_v2(db) }
        sqlite3_busy_timeout(db, 2_000)

        guard let present = names(in: db) else {
            LaunchLog.logger.error("Could not read which indexes the store has")
            return 0
        }
        let missing = all.filter { present.contains($0.table) && !present.contains($0.name) }
        guard !missing.isEmpty else { return 0 }

        let started = ContinuousClock.now
        var built = 0
        for index in missing {
            guard sqlite3_exec(db, index.sql, nil, nil, nil) == SQLITE_OK else {
                let reason = String(cString: sqlite3_errmsg(db))
                LaunchLog.logger.error("Could not add \(index.name, privacy: .public): \(reason, privacy: .public)")
                continue
            }
            built += 1
        }
        LaunchLog.finished("Store indexes added", startedAt: started, count: built)
        return built
    }

    /// The names of the tables and indexes the store has, or nil when it cannot be read.
    private static func names(in db: OpaquePointer) -> Set<String>? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT name FROM sqlite_master", -1, &statement, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(statement) }
        var names: Set<String> = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                if let text = sqlite3_column_text(statement, 0) { names.insert(String(cString: text)) }
            case SQLITE_DONE:
                return names
            default:
                return nil
            }
        }
    }
}
