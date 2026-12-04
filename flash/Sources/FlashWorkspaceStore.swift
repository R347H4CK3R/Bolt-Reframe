import Foundation

enum FlashWorkspaceError: LocalizedError {
    case invalidTitle, limit, unreadable

    var errorDescription: String? {
        switch self {
        case .invalidTitle: "Enter a task name from 1 to 160 characters."
        case .limit: "This workspace has reached its 500-task limit."
        case .unreadable: "The stored workspace could not be safely read. It was left unchanged."
        }
    }
}

struct FlashWorkspaceItem: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var title: String
    var isComplete: Bool

    static func validatedTitle(_ input: String) throws -> String {
        let clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...160).contains(clean.count), clean.utf8.count <= 640 else { throw FlashWorkspaceError.invalidTitle }
        return clean
    }

    static func create(_ input: String) throws -> Self {
        Self(id: UUID(), title: try validatedTitle(input), isComplete: false)
    }
}

struct FlashWorkspaceStore: Sendable {
    private struct Document: Codable {
        let schema: Int
        let tasks: [FlashWorkspaceItem]
    }

    let folder: URL
    private static let maximumBytes = 512_000
    private var file: URL { folder.appendingPathComponent("workspace-v1.json") }

    static func appPrivate() throws -> Self {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        return Self(folder: base.appendingPathComponent("com.nickel.flash", isDirectory: true))
    }

    func load() throws -> [FlashWorkspaceItem] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        do {
            let metadata = try file.resourceValues(forKeys: keys)
            guard metadata.isRegularFile == true, metadata.isSymbolicLink == false,
                  let size = metadata.fileSize, 0 < size, size <= Self.maximumBytes else {
                throw FlashWorkspaceError.unreadable
            }
            let data = try Data(contentsOf: file)
            guard data.count <= Self.maximumBytes else { throw FlashWorkspaceError.unreadable }
            let document = try JSONDecoder().decode(Document.self, from: data)
            guard document.schema == 1 else { throw FlashWorkspaceError.unreadable }
            try Self.validate(document.tasks)
            return document.tasks
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            // A dangling link isn't a new workspace.
            guard (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) == nil else {
                throw FlashWorkspaceError.unreadable
            }
            return []
        } catch {
            throw FlashWorkspaceError.unreadable
        }
    }

    func save(_ tasks: [FlashWorkspaceItem]) throws {
        try Self.validate(tasks)
        _ = try load()  // A corrupted or unsupported old document is never replaced.
        let data = try JSONEncoder().encode(Document(schema: 1, tasks: tasks))
        guard data.count <= Self.maximumBytes else { throw FlashWorkspaceError.limit }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }

    private static func validate(_ tasks: [FlashWorkspaceItem]) throws {
        guard tasks.count <= 500 else { throw FlashWorkspaceError.limit }
        guard Set(tasks.map(\.id)).count == tasks.count else { throw FlashWorkspaceError.unreadable }
        for task in tasks {
            guard try FlashWorkspaceItem.validatedTitle(task.title) == task.title else { throw FlashWorkspaceError.invalidTitle }
        }
    }
}
