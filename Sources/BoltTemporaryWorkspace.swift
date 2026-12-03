import Foundation

enum BoltTemporaryWorkspace {
    private static let prefix = "Bolt-Temporary-"

    static func newRoot(in temporaryDirectory: URL = FileManager.default.temporaryDirectory) -> URL {
        temporaryDirectory.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
    }

    /// App startup only. A forcible process termination cannot run a turn's defer.
    static func discardInterruptedTurns(in temporaryDirectory: URL = FileManager.default.temporaryDirectory) {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let children = try? manager.contentsOfDirectory(at: temporaryDirectory,
                                                               includingPropertiesForKeys: Array(keys)) else { return }
        for child in children {
            let candidate = child.lastPathComponent
            guard candidate.hasPrefix(prefix) else { continue }
            let suffix = String(candidate.dropFirst(prefix.count))
            guard let id = UUID(uuidString: suffix), id.uuidString == suffix,
                  let attributes = try? child.resourceValues(forKeys: keys),
                  attributes.isDirectory == true, attributes.isSymbolicLink == false else { continue }
            try? manager.removeItem(at: child)
        }
    }
}
