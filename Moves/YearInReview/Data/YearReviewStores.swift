import Foundation

/// Where the year in review keeps what the person told it: one small JSON file per year in
/// `Application Support/YearReview/`. Never the timeline store (answers change the story
/// and nothing else) and never UserDefaults (a ledger of flights is too big for it).
enum YearReviewStorage {
    static let folderName = "YearReview"

    /// The folder, made if it is not there yet. Tests pass their own.
    static func directory(_ override: URL? = nil) -> URL {
        let folder: URL
        if let override {
            folder = override
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            folder = base.appendingPathComponent(folderName, isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func read<Value: Decodable>(_ type: Value.Type, from url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func write<Value: Encodable>(_ value: Value, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: [.atomic])
    }
}

/// The person's answers for each year.
enum YearReviewAnswerStore {
    static func fileURL(year: Int, directory: URL? = nil) -> URL {
        YearReviewStorage.directory(directory).appendingPathComponent("answers-\(year).json")
    }

    /// The stored answers, or none yet. A file that no longer reads starts over.
    static func load(year: Int, directory: URL? = nil) -> YearReviewAnswers {
        let url = fileURL(year: year, directory: directory)
        guard var answers = YearReviewStorage.read(YearReviewAnswers.self, from: url) else {
            return YearReviewAnswers(year: year)
        }
        answers.year = year
        return answers
    }

    static func save(_ answers: YearReviewAnswers, directory: URL? = nil) {
        YearReviewStorage.write(answers, to: fileURL(year: answers.year, directory: directory))
    }

    static func remove(year: Int, directory: URL? = nil) {
        try? FileManager.default.removeItem(at: fileURL(year: year, directory: directory))
    }
}

enum ConfirmedFlightLedgerError: Error, Equatable {
    /// The file is not a ledger: neither `{"flights": [...]}` nor an array of flights.
    case notALedger
}

/// Flights from outside Moves (airline confirmations), kept per year.
enum ConfirmedFlightStore {
    static func fileURL(year: Int, directory: URL? = nil) -> URL {
        YearReviewStorage.directory(directory).appendingPathComponent("flights-\(year).json")
    }

    static func flights(year: Int, directory: URL? = nil) -> [ConfirmedFlight] {
        YearReviewStorage.read([ConfirmedFlight].self, from: fileURL(year: year, directory: directory)) ?? []
    }

    /// Reads a ledger file: either `{"flights": [...]}` or a bare array of flights. Splits
    /// it by the year of each flight's `date`, replaces what was stored for those years,
    /// and returns year → flights stored. Cancelled flights are left out.
    @discardableResult
    static func importLedger(at url: URL, directory: URL? = nil) throws -> [Int: Int] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        let data = try Data(contentsOf: url)
        let byYear = try decodeLedger(data)
        var counts: [Int: Int] = [:]
        for (year, flights) in byYear {
            YearReviewStorage.write(flights, to: fileURL(year: year, directory: directory))
            counts[year] = flights.count
        }
        return counts
    }

    static func remove(year: Int, directory: URL? = nil) {
        try? FileManager.default.removeItem(at: fileURL(year: year, directory: directory))
    }

    /// The flights of a ledger file by year, in the file's order, each one once.
    static func decodeLedger(_ data: Data) throws -> [Int: [ConfirmedFlight]] {
        let decoder = JSONDecoder()
        let entries: [LossyFlight]
        if let wrapped = try? decoder.decode(Ledger.self, from: data) {
            entries = wrapped.flights
        } else if let bare = try? decoder.decode([LossyFlight].self, from: data) {
            entries = bare
        } else {
            throw ConfirmedFlightLedgerError.notALedger
        }

        var byYear: [Int: [ConfirmedFlight]] = [:]
        var seen: Set<String> = []
        for entry in entries {
            guard var flight = entry.value, !isCancelled(flight) else { continue }
            flight.from = flight.from.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            flight.to = flight.to.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            flight.date = flight.date.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let year = year(of: flight), seen.insert(flight.id).inserted else { continue }
            byYear[year, default: []].append(flight)
        }
        return byYear
    }

    static func isCancelled(_ flight: ConfirmedFlight) -> Bool {
        let status = flight.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return status == "cancelled" || status == "canceled"
    }

    /// The year of the flight's `date` ("2026-03-14"), or nil when that is not a date.
    static func year(of flight: ConfirmedFlight) -> Int? {
        let parts = flight.date.prefix(10).split(separator: "-")
        guard parts.count == 3, parts[0].count == 4,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        return year
    }

    private struct Ledger: Decodable {
        var flights: [LossyFlight]
    }

    /// One entry of the array; an entry that is not a flight is skipped, not fatal.
    private struct LossyFlight: Decodable {
        var value: ConfirmedFlight?

        init(from decoder: Decoder) throws {
            value = try? ConfirmedFlight(from: decoder)
        }
    }
}
