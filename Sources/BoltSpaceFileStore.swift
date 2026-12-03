import Foundation

enum BoltSpaceFileKind: String, Sendable, Hashable {
    case text, images, pdf, sheets, sites, officeDocument, officeSpreadsheet, officePresentation

    var isOfficeDocument: Bool {
        self == .officeDocument || self == .officeSpreadsheet || self == .officePresentation
    }

    static func forName(_ name: String) -> Self? {
        switch (name as NSString).pathExtension.lowercased() {
        case "txt", "md": .text
        case "png", "jpg", "jpeg", "heic", "heif", "gif": .images
        case "pdf": .pdf
        case "csv", "tsv": .sheets
        case "webloc": .sites
        case "docx", "pages": .officeDocument
        case "xlsx", "numbers": .officeSpreadsheet
        case "pptx", "key": .officePresentation
        default: nil
        }
    }
}

enum BoltSpaceFileError: LocalizedError {
    case unsupported, unsafe, tooLarge, libraryFull, invalidPDF, invalidOffice, invalidBookmark
    var errorDescription: String? {
        switch self {
        case .unsupported: "Space supports text, images, PDFs, CSV/TSV, common Office/iWork files, and saved web links."
        case .unsafe: "Space could not read this as a regular local file."
        case .tooLarge: "That file exceeds the Space import limit."
        case .libraryFull: "Space storage is full. No items were replaced."
        case .invalidPDF: "This file does not appear to be a PDF."
        case .invalidOffice: "Space could not identify that as a supported packaged Office or iWork file."
        case .invalidBookmark: "This is not a saved HTTP or HTTPS web link."
        }
    }
}

struct BoltSpaceImportedFile: Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let kind: BoltSpaceFileKind
    let bytes: Int
    let date: Date
    var storageName: String { id.uuidString + "--" + name }
}

struct BoltSpaceFileStore: Sendable {
    let folder: URL
    var fileLimit = 16 * 1024 * 1024
    var totalLimit = 128 * 1024 * 1024
    var itemLimit = 128
    private let chunk = 128 * 1024
    private let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .creationDateKey]

    private final class MutationGate: @unchecked Sendable {
        let lock = NSLock()
        // Every reference is made under lock. The folder is recovered at most once per process.
        var recoveredFolders: Set<String> = []
    }
    private static let mutations = MutationGate()

    static func device() throws -> Self {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        return Self(folder: root.appendingPathComponent("BoltSpaceLocalFiles", isDirectory: true))
    }

    func records() throws -> [BoltSpaceImportedFile] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        try requireFolder()
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
            options: .skipsHiddenFiles).compactMap { path in
            let raw = path.lastPathComponent
            guard raw.count > 38, raw.dropFirst(36).hasPrefix("--"),
                  let id = UUID(uuidString: String(raw.prefix(36))) else { return nil }
            let name = String(raw.dropFirst(38))
            guard let kind = BoltSpaceFileKind.forName(name), cleanName(name) == name else { return nil }
            let meta = try path.resourceValues(forKeys: keys)
            guard meta.isRegularFile == true, meta.isSymbolicLink != true, let size = meta.fileSize else { return nil }
            return BoltSpaceImportedFile(id: id, name: name, kind: kind, bytes: size,
                                         date: meta.creationDate ?? .distantPast)
        }.sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date > $1.date }
    }

    func localURL(_ file: BoltSpaceImportedFile) throws -> URL {
        try requireFolder()
        guard cleanName(file.name) == file.name, BoltSpaceFileKind.forName(file.name) == file.kind else {
            throw BoltSpaceFileError.unsafe
        }
        let result = folder.appendingPathComponent(file.storageName, isDirectory: false)
        let meta = try result.resourceValues(forKeys: keys)
        guard meta.isRegularFile == true, meta.isSymbolicLink != true,
              let size = meta.fileSize, size == file.bytes, size <= fileLimit else { throw BoltSpaceFileError.unsafe }
        return result
    }

    func remove(_ file: BoltSpaceImportedFile) throws {
        try Self.mutations.lock.withLock {
            try FileManager.default.removeItem(at: localURL(file))
        }
    }

    func importFile(_ source: URL) throws -> BoltSpaceImportedFile {
        try Self.mutations.lock.withLock {
            try recoverInterruptedImports()
            return try importFileLocked(source)
        }
    }

    // Called only within the mutation gate; read-only records() does not take that gate.
    private func recoverInterruptedImports() throws {
        let key = folder.standardizedFileURL.path
        guard !Self.mutations.recoveredFolders.contains(key) else { return }
        let fm = FileManager.default
        if fm.fileExists(atPath: folder.path) {
            try requireFolder()
            for child in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) {
                let name = child.lastPathComponent
                guard name.hasPrefix(".incoming-") else { continue }
                let suffix = String(name.dropFirst(".incoming-".count))
                guard let uuid = UUID(uuidString: suffix), uuid.uuidString == suffix else { continue }
                guard let values = try? child.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                      values.isRegularFile == true, values.isSymbolicLink == false else { continue }
                try fm.removeItem(at: child)
            }
        }
        Self.mutations.recoveredFolders.insert(key)
    }

    private func importFileLocked(_ source: URL) throws -> BoltSpaceImportedFile {
        guard source.isFileURL, let kind = BoltSpaceFileKind.forName(source.lastPathComponent) else {
            throw BoltSpaceFileError.unsupported
        }
        let fm = FileManager.default
        let meta = try source.resourceValues(forKeys: keys)
        guard meta.isRegularFile == true, meta.isSymbolicLink != true else { throw BoltSpaceFileError.unsafe }
        let limit = kind == .sites ? min(fileLimit, 16 * 1024) : fileLimit
        if let size = meta.fileSize, size > limit { throw BoltSpaceFileError.tooLarge }
        let old = try records()
        guard old.count < itemLimit else { throw BoltSpaceFileError.libraryFull }
        let remaining = old.reduce(totalLimit) { max(0, $0 - $1.bytes) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: attributes(0o700))
        try requireFolder()
        let id = UUID()
        let name = cleanName(source.lastPathComponent)
        let finalURL = folder.appendingPathComponent(id.uuidString + "--" + name, isDirectory: false)
        let stage = folder.appendingPathComponent(".incoming-" + id.uuidString, isDirectory: false)
        guard fm.createFile(atPath: stage.path, contents: nil, attributes: attributes(0o600)) else {
            throw BoltSpaceFileError.unsafe
        }
        defer { try? fm.removeItem(at: stage) }
        let src = try FileHandle(forReadingFrom: source)
        defer { try? src.close() }
        let dst = try FileHandle(forWritingTo: stage)
        defer { try? dst.close() }
        var total = 0
        var prefix = Data()
        while let part = try src.read(upToCount: chunk), !part.isEmpty {
            if total + part.count > limit { throw BoltSpaceFileError.tooLarge }
            if prefix.count < 5 { prefix.append(part.prefix(5 - prefix.count)) }
            total += part.count
            if total > remaining { throw BoltSpaceFileError.libraryFull }
            try dst.write(contentsOf: part)
        }
        try dst.close()
        if kind == .pdf && prefix != Data("%PDF-".utf8) { throw BoltSpaceFileError.invalidPDF }
        if kind.isOfficeDocument && prefix.prefix(4) != Data([0x50, 0x4b, 0x03, 0x04]) {
            throw BoltSpaceFileError.invalidOffice
        }
        if kind == .sites { _ = try Self.bookmarkText(at: stage) }
        try fm.moveItem(at: stage, to: finalURL)
        let date = (try? finalURL.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        return BoltSpaceImportedFile(id: id, name: name, kind: kind, bytes: total, date: date)
    }

    static func bookmarkText(at url: URL) throws -> String {
        let f = try FileHandle(forReadingFrom: url)
        defer { try? f.close() }
        let bytes = try f.read(upToCount: 16 * 1024 + 1) ?? Data()
        guard bytes.count <= 16 * 1024,
              let fields = (try? PropertyListSerialization.propertyList(from: bytes, options: [], format: nil)) as? [String: Any],
              let address = fields["URL"] as? String, address.utf8.count <= 4096,
              let parts = URLComponents(string: address),
              ["http","https"].contains(parts.scheme?.lowercased() ?? ""),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil else {
            throw BoltSpaceFileError.invalidBookmark
        }
        return address
    }

    private func requireFolder() throws {
        let meta = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard meta.isDirectory == true, meta.isSymbolicLink != true else { throw BoltSpaceFileError.unsafe }
    }

    private func cleanName(_ value: String) -> String {
        let suffix = (value as NSString).pathExtension.lowercased()
        let stem = (value as NSString).deletingPathExtension
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let clean = stem.unicodeScalars.map { allowed.contains($0) ? String($0) : "_" }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = String(clean.unicodeScalars.prefix(52))
        return (base.isEmpty ? "Imported" : base) + "." + suffix
    }

    private func attributes(_ permissions: Int) -> [FileAttributeKey: Any] {
        var result: [FileAttributeKey: Any] = [.posixPermissions: permissions]
        #if os(iOS)
        result[.protectionKey] = FileProtectionType.completeUntilFirstUserAuthentication
        #endif
        return result
    }
}
