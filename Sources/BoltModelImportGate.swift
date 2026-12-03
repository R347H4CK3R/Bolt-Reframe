import Foundation

enum BoltModelImportGate {
    private static let lock = NSLock()

    static func exclusive<T>(_ operation: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try operation()
    }

    private static func isCanonicalStage(_ name: String) -> Bool {
        let prefix = ".import-"
        let suffix = ".gguf"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix),
              name.count == prefix.count + 36 + suffix.count else { return false }
        let candidate = String(name.dropFirst(prefix.count).dropLast(suffix.count))
        return UUID(uuidString: candidate)?.uuidString == candidate
    }

    // Call only while holding the import gate. Never follow symlinks or descend into directories.
    static func discardInterruptedStages(in home: URL) {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey]
        guard let entries = try? manager.contentsOfDirectory(at: home, includingPropertiesForKeys: Array(keys)) else {
            return
        }
        for entry in entries where isCanonicalStage(entry.lastPathComponent) {
            guard let values = try? entry.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink == false else { continue }
            try? manager.removeItem(at: entry)
        }
    }
}
