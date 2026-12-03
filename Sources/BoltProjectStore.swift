import Foundation

struct BoltLocalProject: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var title: String
    var brief = ""
    var notes = ""
    var tasks: [TaskItem] = []
    fileprivate(set) var attachments: [Attachment] = []
    fileprivate(set) var modified = Date()

    struct TaskItem: Identifiable, Codable, Equatable, Sendable {
        var id = UUID()
        let title: String
        var isDone = false
    }

    struct Attachment: Identifiable, Codable, Equatable, Sendable {
        let id: UUID
        let displayName: String
        let kind: String
        let bytes: Int
    }
}

enum BoltProjectError: LocalizedError {
    case invalidProject, projectLimit, invalidAttachment, attachmentLimit, attachmentUnavailable, invalidStorage, changedElsewhere

    var errorDescription: String? {
        switch self {
        case .invalidProject: "Use a title, at most 80 short tasks, and shorter brief or notes."
        case .projectLimit: "This library can hold up to 64 projects."
        case .invalidAttachment: "Choose a supported document or image under 8 MB. Links to other files are not accepted."
        case .attachmentLimit: "This project can hold up to 20 files."
        case .attachmentUnavailable: "This file is not available in this project."
        case .invalidStorage: "Bolt could not safely open the local Projects library."
        case .changedElsewhere: "This project changed in another window. Reopen it before editing."
        }
    }
}

struct BoltProjectStore {
    static let maximumAttachmentBytes = 8_000_000
    private static let largestMetadata = 262_144
    private static let supported: Set<String> = ["txt","md","rtf","csv","json","pdf","jpg","jpeg","png","docx","xlsx","pptx"]
    private let root: URL
    private let fm = FileManager.default

    init(root: URL) throws {
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try Self.checkDirectory(root)
        var securedRoot = root
        #if os(iOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try securedRoot.setResourceValues(values)
        #endif
        self.root = securedRoot
    }

    func list() throws -> [BoltLocalProject] {
        try folders().map { try read($0) }.sorted {
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    func read(_ id: UUID) throws -> BoltLocalProject {
        let dir = directory(id)
        try Self.checkDirectory(dir)
        let data = try boundedRead(dir.appendingPathComponent("project.json"), limit: Self.largestMetadata)
        let project = try JSONDecoder().decode(BoltLocalProject.self, from: data)
        guard project.id == id else { throw BoltProjectError.invalidStorage }
        try validate(project)
        return project
    }

    func create(title: String) throws -> BoltLocalProject {
        guard try folders().count < 64 else { throw BoltProjectError.projectLimit }
        let project = BoltLocalProject(id: UUID(), title: title.trimmingCharacters(in: .whitespacesAndNewlines))
        try validate(project)
        let dir = directory(project.id)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        do {
            return try write(project)
        } catch {
            try? fm.removeItem(at: dir)
            throw error
        }
    }

    @discardableResult
    func save(_ draft: BoltLocalProject) throws -> BoltLocalProject {
        let original = try read(draft.id)
        guard original.modified == draft.modified, original.attachments == draft.attachments else {
            throw BoltProjectError.changedElsewhere
        }
        return try write(draft)
    }

    func attach(_ originalURL: URL, to draft: BoltLocalProject) throws -> BoltLocalProject {
        let original = try read(draft.id)
        guard original.modified == draft.modified, original.attachments == draft.attachments else {
            throw BoltProjectError.changedElsewhere
        }
        guard draft.attachments.count < 20 else { throw BoltProjectError.attachmentLimit }
        let kind = originalURL.pathExtension.lowercased()
        let name = originalURL.lastPathComponent
        guard Self.supported.contains(kind), !name.isEmpty, name.utf8.count <= 200, Self.isSafeText(name, multiline: false) else {
            throw BoltProjectError.invalidAttachment
        }
        let bytes: Data
        do { bytes = try boundedRead(originalURL, limit: Self.maximumAttachmentBytes) }
        catch { throw BoltProjectError.invalidAttachment }
        let item = BoltLocalProject.Attachment(id: UUID(), displayName: name, kind: kind, bytes: bytes.count)
        var changed = draft
        changed.attachments.append(item)
        try validate(changed)
        let destination = attachmentURL(item, in: draft.id)
        do {
            try bytes.write(to: destination, options: Self.options([.withoutOverwriting]))
            return try write(changed)
        } catch {
            try? fm.removeItem(at: destination)
            throw error
        }
    }

    func fileURL(_ item: BoltLocalProject.Attachment, in id: UUID) throws -> URL {
        guard try read(id).attachments.contains(item) else { throw BoltProjectError.attachmentUnavailable }
        let url = attachmentURL(item, in: id)
        let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info?.isRegularFile == true, info?.isSymbolicLink == false, info?.fileSize == item.bytes else {
            throw BoltProjectError.attachmentUnavailable
        }
        return url
    }

    private func folders() throws -> [UUID] {
        try Self.checkDirectory(root)
        return try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            .compactMap { url in
                guard let id = UUID(uuidString: url.lastPathComponent), id.uuidString == url.lastPathComponent else { return nil }
                try Self.checkDirectory(url)
                return id
            }
    }

    private func write(_ draft: BoltLocalProject) throws -> BoltLocalProject {
        try validate(draft)
        var record = draft
        record.title = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
        record.modified = Date()
        let bytes = try JSONEncoder().encode(record)
        guard bytes.count <= Self.largestMetadata else { throw BoltProjectError.invalidProject }
        let dir = directory(record.id)
        try Self.checkDirectory(dir)
        try bytes.write(to: dir.appendingPathComponent("project.json"), options: Self.options([.atomic]))
        return record
    }

    private func validate(_ project: BoltLocalProject) throws {
        let title = project.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.utf8.count <= 160, Self.isSafeText(title, multiline: false),
              project.brief.utf8.count <= 24_000, Self.isSafeText(project.brief, multiline: true),
              project.notes.utf8.count <= 32_000, Self.isSafeText(project.notes, multiline: true),
              project.tasks.count <= 80, Set(project.tasks.map(\.id)).count == project.tasks.count,
              project.tasks.allSatisfy({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                  $0.title.utf8.count <= 240 && Self.isSafeText($0.title, multiline: false) }),
              project.attachments.count <= 20, Set(project.attachments.map(\.id)).count == project.attachments.count,
              project.attachments.allSatisfy({ Self.supported.contains($0.kind) &&
                  !$0.displayName.isEmpty && $0.displayName.utf8.count <= 200 &&
                  Self.isSafeText($0.displayName, multiline: false) &&
                  (1...Self.maximumAttachmentBytes).contains($0.bytes) }) else {
            throw BoltProjectError.invalidProject
        }
    }

    private func boundedRead(_ url: URL, limit: Int) throws -> Data {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, (1...limit).contains(size) else { throw BoltProjectError.invalidStorage }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: limit + 1) ?? Data()
        guard bytes.count == size else { throw BoltProjectError.invalidStorage }
        return bytes
    }

    private func directory(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }

    private func attachmentURL(_ item: BoltLocalProject.Attachment, in id: UUID) -> URL {
        directory(id).appendingPathComponent(item.id.uuidString).appendingPathExtension(item.kind)
    }

    private static func checkDirectory(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink == false else { throw BoltProjectError.invalidStorage }
    }

    private static func isSafeText(_ value: String, multiline: Bool) -> Bool {
        value.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) || (multiline && [9, 10, 13].contains($0.value)) }
    }

    private static func options(_ base: Data.WritingOptions) -> Data.WritingOptions {
        #if os(iOS)
        base.union(.completeFileProtection)
        #else
        base
        #endif
    }
}
