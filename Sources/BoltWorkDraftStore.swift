import Foundation

struct BoltTaskDraft: Codable, Equatable, Sendable {
    var title = ""
    var outcome = ""
    var details = ""
    var nextStep = ""

    var hasContent: Bool {
        [title, outcome, details, nextStep].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

struct BoltWorkDraftStore {
    enum Failure: LocalizedError {
        case invalidDraft, invalidStorage

        var errorDescription: String? {
            switch self {
            case .invalidDraft: "Write a task and shorten any oversized Work fields before saving."
            case .invalidStorage: "Bolt could not safely open the saved Work draft."
            }
        }
    }

    private static let fileLimit = 65_536
    private let directory: URL
    private let manager = FileManager.default
    private var file: URL { directory.appendingPathComponent("work-draft.json") }

    init(directory: URL) throws {
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.checkDirectory(directory)
        var local = directory
        #if os(iOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try local.setResourceValues(values)
        #endif
        self.directory = local
    }

    func load() throws -> BoltTaskDraft {
        try Self.checkDirectory(directory)
        guard manager.fileExists(atPath: file.path) else { return BoltTaskDraft() }
        let expected = try fileSize()
        let reader = try FileHandle(forReadingFrom: file)
        defer { try? reader.close() }
        let data = try reader.read(upToCount: Self.fileLimit + 1) ?? Data()
        guard data.count == expected else { throw Failure.invalidStorage }
        let persisted = try JSONDecoder().decode(BoltTaskDraft.self, from: data)
        guard Self.valid(persisted) else { throw Failure.invalidStorage }
        return persisted
    }

    func save(_ draft: BoltTaskDraft) throws {
        try Self.checkDirectory(directory)
        guard Self.valid(draft), draft.hasContent else { throw Failure.invalidDraft }
        let data = try JSONEncoder().encode(draft)
        guard data.count <= Self.fileLimit else { throw Failure.invalidDraft }
        if manager.fileExists(atPath: file.path) { _ = try fileSize() }
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }

    private func fileSize() throws -> Int {
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, (1...Self.fileLimit).contains(size) else { throw Failure.invalidStorage }
        return size
    }

    private static func checkDirectory(_ value: URL) throws {
        let info = try value.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink == false else { throw Failure.invalidStorage }
    }

    private static func valid(_ draft: BoltTaskDraft) -> Bool {
        func allowed(_ text: String, _ bytes: Int, multiline: Bool) -> Bool {
            text.utf8.count <= bytes && text.unicodeScalars.allSatisfy {
                !CharacterSet.controlCharacters.contains($0) || (multiline && [9, 10, 13].contains($0.value))
            }
        }
        return allowed(draft.title, 240, multiline: false) && allowed(draft.outcome, 1_600, multiline: true)
            && allowed(draft.details, 24_000, multiline: true) && allowed(draft.nextStep, 1_600, multiline: true)
    }
}
