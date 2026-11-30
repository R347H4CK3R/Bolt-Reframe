import Foundation

struct BoltChatHistory {
    struct Citation: Codable, Sendable {
        let id: Int
        let title: String
        let url: URL
    }
    struct Entry: Codable, Sendable {
        let isUser: Bool
        let text: String
        let sources: [Citation]
    }
    struct Session: Codable, Identifiable, Sendable {
        let id: UUID
        let updated: Date
        let entries: [Entry]

        var title: String {
            guard let first = entries.first(where: { $0.isUser }) else { return "Bolt chat" }
            return String(first.text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(70))
        }
    }
    private let folder: URL
    private let maxSessionBytes = 16 * 1024 * 1024

    init(folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.folder = folder
    }
    private func path(_ id: UUID) -> URL {
        folder.appendingPathComponent(id.uuidString, isDirectory: false).appendingPathExtension("json")
    }
    func save(_ session: Session) throws {
        guard !session.entries.isEmpty else { return }
        let data = try JSONEncoder().encode(session)
        guard data.count <= maxSessionBytes else {
            throw CocoaError(.fileWriteOutOfSpace, userInfo: [NSLocalizedDescriptionKey: "This chat is very large. Export it or start a new one."])
        }
        #if os(iOS)
        try data.write(to: path(session.id), options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: path(session.id), options: [.atomic])
        #endif
    }
    func load(_ id: UUID) throws -> Session? {
        let url = path(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize,
              size <= maxSessionBytes else { throw CocoaError(.fileReadCorruptFile) }
        let session = try JSONDecoder().decode(Session.self, from: Data(contentsOf: url, options: .mappedIfSafe))
        guard session.id == id else { throw CocoaError(.fileReadCorruptFile) }
        return session
    }
    func ids() throws -> [UUID] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
                                                    options: [.skipsHiddenFiles])
            .compactMap { url -> (UUID, Date)? in
                guard url.pathExtension == "json", let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { return nil }
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                return (id, date)
            }
            .sorted { $0.1 == $1.1 ? $0.0.uuidString < $1.0.uuidString : $0.1 > $1.1 }
            .map(\.0)
    }
    func page(limit: Int) throws -> (rows: [Session], hasOlder: Bool) {
        let all = try ids()
        let count = max(1, limit)
        return (all.prefix(count).compactMap { try? load($0) }, all.count > count)
    }

    func delete(_ id: UUID) throws {
        let url = path(id)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    func relevant(to query: String, excluding current: UUID) -> [String] {
        let tokens = Self.terms(query)
        guard !tokens.isEmpty, let all = try? ids() else { return [] }
        var seen = Set<String>()
        var ranked: [(String, Int)] = []
        for id in all.lazy.filter({ $0 != current }).prefix(20) {
            guard let bytes = (try? path(id).resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
                  bytes <= 512 * 1024, let session = try? load(id) else { continue }
            for entry in session.entries.reversed().lazy.filter(\.isUser).prefix(30) {
                let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let lower = text.lowercased()
                guard !text.isEmpty, !lower.contains("://"), !lower.contains("@"),
                      !Self.privateTerms.contains(where: { lower.contains($0) }),
                      seen.insert(lower).inserted else { continue }
                let score = tokens.intersection(Self.terms(text)).count
                if score > 0 { ranked.append((String(text.prefix(145)), score)) }
            }
        }
        return ranked.enumerated().sorted {
            $0.element.1 == $1.element.1 ? $0.offset < $1.offset : $0.element.1 > $1.element.1
        }.prefix(2).map { $0.element.0 }
    }
    private static func terms(_ text: String) -> Set<String> {
        Set(text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .filter { $0.count >= 4 && !stopWords.contains(String($0)) }.map(String.init))
    }
    private static let stopWords: Set<String> = ["with","your","that","what","this","help","would","could","about","have","please","want","make"]
    private static let privateTerms = ["password", "passcode", "secret", "private key", "api key", "access token", "bank account", "social security", "verification code"]
}
