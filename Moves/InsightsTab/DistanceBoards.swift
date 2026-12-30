import Foundation
import Security
import Observation

struct DistanceRequest: Identifiable, Equatable {
    let id = UUID()
    var board: BoardLink?
    var copy: MonthlyCopy?

    init() {}

    /// Links select an existing board. They can never create, post, remove, set
    /// an edit token, or change the server the app is willing to contact.
    init?(url: URL) {
        guard url.scheme == "moves", url.host == "distance" else { return nil }
        if url.fragment != nil {
            guard let copy = MonthlyCopy(url: url) else { return nil }
            self.copy = copy
            return
        }
        if url.path.isEmpty || url.path == "/" { return }
        guard url.pathComponents.count == 2, let id = UUID(uuidString: url.lastPathComponent) else { return nil }
        let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "invite" })?.value
        board = BoardLink(id: id, invite: value.flatMap(UUID.init(uuidString:)))
    }
}

struct BoardLink: Hashable, Codable, Identifiable {
    var id: UUID
    var invite: UUID?

    func url(base: URL, inviting: Bool) -> URL {
        var parts = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        var fragment = "board=\(id.uuidString.lowercased())"
        if inviting, let invite { fragment += "&invite=\(invite.uuidString.lowercased())" }
        parts.fragment = fragment
        return parts.url!
    }
}

struct DistanceBoard: Decodable {
    struct Row: Decodable {
        let name: String
        let tenthsKm: Int
        let mine: Bool
    }
    let id: UUID
    let activity: DistanceActivity
    let month: Int
    let invite: UUID?
    let canPost: Bool
    let rows: [Row]
    var mine: Row? { rows.first(where: \.mine) }
    var monthTitle: String {
        let calendar = Calendar(identifier: .gregorian)
        guard let date = calendar.date(from: DateComponents(year: month / 100, month: month % 100)) else { return "" }
        return date.formatted(.dateTime.month(.wide).year())
    }
}

/// One device-only key per group. Never synchronize membership through the timeline,
/// preferences, shared app group, or iCloud. Save before posting, even on a lost response.
struct BoardMembership: Codable, Identifiable {
    let link: BoardLink
    let activity: DistanceActivity
    let key: UUID
    let owner: Bool
    var id: UUID { link.id }
}

@MainActor @Observable
final class BoardLibrary {
    private(set) var saved: [BoardMembership] = []
    let base: URL
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: MovesAppIdentity.bundleIdentifier + ".distance",
         kSecAttrAccount as String: base.absoluteString]
    }

    init(base: URL) {
        self.base = base
        var read = query
        read[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(read as CFDictionary, &result)
        if status == errSecItemNotFound { return }
        if status == errSecSuccess, let bytes = result as? Data,
           let rows = try? JSONDecoder().decode([BoardMembership].self, from: bytes) {
            saved = rows
        } else { unavailable = true }
    }

    private(set) var unavailable = false

    func member(_ id: UUID) -> BoardMembership? { saved.first { $0.id == id } }

    func remember(_ link: BoardLink, activity: DistanceActivity, owner: Bool) throws -> BoardMembership {
        if let member = member(link.id) { return member }
        let entry = BoardMembership(link: link, activity: activity, key: UUID(), owner: owner)
        try replace([entry] + saved)
        return entry
    }

    func forget(_ id: UUID) throws { try replace(saved.filter { $0.id != id }) }

    private func replace(_ entries: [BoardMembership]) throws {
        guard !unavailable else { throw BoardError.storage }
        let attrs: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(entries),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attrs) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw BoardError.storage }
        saved = entries
    }
}

enum BoardError: LocalizedError {
    case storage, gone, invalid, conflict, offline, unavailable
    var errorDescription: String? {
        switch self {
        case .storage: "Unlock your device to access your leaderboards."
        case .gone: "This leaderboard has closed or expired."
        case .invalid: "Check your nickname and distance."
        case .conflict: "Refresh the month or try another nickname."
        case .offline: "Couldn’t reach Moves. Check your connection and try again."
        case .unavailable: "Leaderboards are unavailable in this build."
        }
    }
}

struct BoardPayload: Encodable {
    let board: UUID
    var invite: UUID?
    var activity: DistanceActivity?
    var name: String?
    var month: Int?
    var tenthsKm: Int?
}

private final class NoBoardRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum BoardAPI {
    enum Action: String { case create, view, post, remove, close }

    static func send(_ action: Action, base: URL, key: UUID?, payload: BoardPayload) async throws -> DistanceBoard? {
        var request = URLRequest(url: base.appending(path: "api/boards/" + action.rawValue), timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key { request.setValue("Bearer \(key.uuidString)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(payload)
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request, delegate: NoBoardRedirects())
        switch (response as? HTTPURLResponse)?.statusCode {
        case 204 where action == .close: return nil
        case 200:
            let board = try JSONDecoder().decode(DistanceBoard.self, from: data)
            guard board.id == payload.board else { throw BoardError.offline }
            return board
        case 400: throw BoardError.invalid
        case 404: throw BoardError.gone
        case 409: throw BoardError.conflict
        default: throw BoardError.offline
        }
    }
}

/// A copy passed around a group chat. The link contains exactly these rows. No
/// upload, account, or service is needed. A new link cannot change an earlier copy.
struct MonthlyCopy: Hashable {
    struct Entry: Hashable {
        let name: String
        let tenthsKm: Int
    }
    let activity: DistanceActivity
    let month: Int
    var entries: [Entry]

    static func currentMonth(now: Date = .now) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.component(.year, from: now) * 100 + calendar.component(.month, from: now)
    }

    init(activity: DistanceActivity, month: Int = Self.currentMonth(), entries: [Entry] = []) {
        self.activity = activity
        self.month = month
        self.entries = entries
    }

    init?(url: URL) {
        guard let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment,
              fragment.utf8.count <= 8192 else { return nil }
        var encoded = URLComponents()
        encoded.percentEncodedQuery = fragment
        guard let items = encoded.queryItems,
              let mode = items.first(where: { $0.name == "mode" })?.value,
              let activity = DistanceActivity(rawValue: mode),
              let raw = items.first(where: { $0.name == "monthly" })?.value,
              let month = Int(raw), (200001...299912).contains(month), (1...12).contains(month % 100)
        else { return nil }
        self.init(activity: activity, month: month)
        for score in items where score.name == "score" {
            guard let pair = score.value?.split(separator: ".", maxSplits: 1), pair.count == 2,
                  let distance = Int(pair[0]), (0...1_000_000).contains(distance),
                  Self.valid(String(pair[1])) else { return nil }
            let name = String(pair[1])
            guard !entries.contains(where: { $0.name.lowercased() == name.lowercased() }) else { return nil }
            entries.append(Entry(name: name, tenthsKm: distance))
        }
        guard !entries.isEmpty else { return nil }
    }

    static func valid(_ name: String) -> Bool {
        !name.isEmpty && name.utf16.count <= 24 && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
            && !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    func adding(name: String, score: Int) -> Self {
        var copy = self
        copy.entries.removeAll { $0.name.lowercased() == name.lowercased() }
        copy.entries.append(Entry(name: name, tenthsKm: score))
        copy.entries.sort { $0.tenthsKm > $1.tenthsKm }
        return copy
    }

    func url(base: URL) -> URL? {
        var items = URLComponents()
        items.queryItems = [URLQueryItem(name: "monthly", value: String(month)),
                            URLQueryItem(name: "mode", value: activity.rawValue)] +
            entries.map { URLQueryItem(name: "score", value: "\($0.tenthsKm).\($0.name)") }
        guard let fragment = items.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B"),
              fragment.utf8.count <= 8192 else { return nil }
        var result = URLComponents(url: base, resolvingAgainstBaseURL: false)
        result?.percentEncodedFragment = fragment
        return result?.url
    }
}
