import Foundation

enum BoltSuggestionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case feature = "Add a feature"
    case change = "Change something"
    case fix = "Fix a problem"
    var id: Self { self }
}

struct BoltSuggestion: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let kind: BoltSuggestionKind
    let text: String
    let created: Date
    let acceptance: String?

    var sharedText: String {
        let body = "Bolt suggestion: \(kind.rawValue)\n\n\(text)"
        return acceptance.map { body + "\n\nHow to verify: " + $0 } ?? body
    }

    var implementationRequest: String {
        "Bolt request for the next update\n\n" + sharedText
    }
}

enum BoltSuggestionError: LocalizedError {
    case empty, tooLong, acceptanceTooLong, full, unsupportedData
    var errorDescription: String? {
        switch self {
        case .empty: "Write what you’d like Bolt to change."
        case .tooLong: "Keep this suggestion under 1,500 characters."
        case .acceptanceTooLong: "Keep the test description under 600 characters."
        case .full: "You have 50 drafts. Remove one before saving another."
        case .unsupportedData: "Couldn’t open your drafts. Nothing was overwritten."
        }
    }
}

struct BoltSuggestionStore: Sendable {
    private struct Snapshot: Codable {
        let schema: Int
        let drafts: [BoltSuggestion]
    }

    private let file: URL
    private(set) var drafts: [BoltSuggestion]

    static func open(_ file: URL) throws -> Self {
        let bytes: Data
        do { bytes = try Data(contentsOf: file) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Self(file: file, drafts: [])
        }
        guard bytes.count <= 512_000 else { throw BoltSuggestionError.unsupportedData }
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: bytes)
        guard snapshot.schema == 1, snapshot.drafts.count <= 50,
              Set(snapshot.drafts.map(\.id)).count == snapshot.drafts.count else {
            throw BoltSuggestionError.unsupportedData
        }
        return Self(file: file, drafts: snapshot.drafts)
    }

    static func clean(_ input: String) throws -> String {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw BoltSuggestionError.empty }
        guard text.count <= 1_500, text.utf8.count <= 6_000 else { throw BoltSuggestionError.tooLong }
        return text
    }

    mutating func add(_ kind: BoltSuggestionKind, text: String, acceptance: String? = nil, at date: Date) throws {
        let text = try Self.clean(text)
        let check = acceptance?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (check?.count ?? 0) <= 600, (check?.utf8.count ?? 0) <= 2_400 else {
            throw BoltSuggestionError.acceptanceTooLong
        }
        guard drafts.count < 50 else { throw BoltSuggestionError.full }
        try save([BoltSuggestion(id: UUID(), kind: kind, text: text, created: date, acceptance: check?.isEmpty == false ? check : nil)] + drafts)
    }

    mutating func remove(_ id: UUID) throws {
        let remaining = drafts.filter { $0.id != id }
        guard remaining.count != drafts.count else { return }
        try save(remaining)
    }

    private mutating func save(_ items: [BoltSuggestion]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = try JSONEncoder().encode(Snapshot(schema: 1, drafts: items))
        try bytes.write(to: file, options: .atomic)
        drafts = items
    }
}

enum BoltSuggestionQuickChange {
    case largerChat, standardChat, offline, online

    static func explicit(_ text: String) -> Self? {
        let phrase = text.lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        switch phrase {
        case "make chat text larger", "make chat text bigger", "larger chat text": return .largerChat
        case "use standard chat text", "restore normal chat text": return .standardChat
        case "work offline", "go offline": return .offline
        case "go online", "switch to auto": return .online
        default: return nil
        }
    }

    static func automatic(_ text: String, enabled: Bool) -> Self? {
        guard enabled, let change = explicit(text) else { return nil }
        switch change {
        case .largerChat, .standardChat: return change
        case .offline, .online: return nil
        }
    }

    var label: String {
        switch self {
        case .largerChat: "Use larger chat text"
        case .standardChat: "Use standard chat text"
        case .offline: "Work offline"
        case .online: "Switch to Auto"
        }
    }
}
