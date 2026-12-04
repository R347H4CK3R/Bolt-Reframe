import Darwin
import Foundation

/// Test-only synchronous staging seam. No network transport, activation or model loading is supplied.
enum BoltV4DownloadStaging {
    private static let chunkBytes = 256 * 1024

    struct State {
        let foreground: Bool
        let online: Bool
        let generation: UUID
    }

    enum Checkpoint: Equatable {
        case beforeRequest, beforeRead, beforeWrite, beforeVerification, beforeReceipt
    }
    enum Rejection: Error {
        case inactive, unsafeDirectory, invalidResponse, invalidChunk, incomplete
    }

    /// Read returns at most the requested number of bytes; nil means end of response.
    /// The synthetic provider may not consult real endpoints.
    struct Response {
        let url: URL
        let status: Int
        let redirected: Bool
        let contentEncoding: String?
        let contentLength: Int64
        let read: (Int) throws -> Data?
    }

    /// Lifetime-bound evidence only. No pathname, activator or inference API is exposed.
    final class Receipt {
        let artifactID: String
        let byteCount: Int64
        private let directory: URL
        private let lease: BoltModelStageVerifier.Lease

        fileprivate init(artifactID: String, byteCount: Int64, directory: URL,
                         lease: BoltModelStageVerifier.Lease) {
            self.artifactID = artifactID
            self.byteCount = byteCount
            self.directory = directory
            self.lease = lease
        }

        deinit { try? FileManager.default.removeItem(at: directory) }
    }

    /// appOwnedRoot is a trusted app-local temporary directory, including its ancestors.
    static func stage(entry: BoltModelCatalogPolicy.Entry, approved: String?,
                      capacity: BoltModelCatalogPolicy.Capacity, expectedGeneration: UUID,
                      appOwnedRoot: URL, current: (Checkpoint) throws -> State,
                      open: (URL) throws -> Response) throws -> Receipt {
        func assertActive(_ checkpoint: Checkpoint) throws {
            try Task.checkCancellation()
            let state = try current(checkpoint)
            guard state.foreground && state.online && state.generation == expectedGeneration else {
                throw Rejection.inactive
            }
        }

        let permit = try BoltModelCatalogPolicy.authorize(entry, approved: approved, capacity: capacity)
        try assertActive(.beforeRequest)
        let response = try open(permit.url)
        guard !response.redirected, response.status == 200,
              response.url.absoluteString == permit.url.absoluteString,
              response.contentLength == permit.expectedBytes,
              response.contentEncoding == nil || response.contentEncoding?.lowercased() == "identity"
        else { throw Rejection.invalidResponse }

        try assertActive(.beforeRead)
        let directory = try makePrivateDirectory(in: appOwnedRoot)
        var transferred = false
        defer { if !transferred { try? FileManager.default.removeItem(at: directory) } }
        let leaf = "pending.gguf"
        let path = directory.appendingPathComponent(leaf).path
        let fd = path.withCString {
            Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        }
        guard fd >= 0 else { throw Rejection.unsafeDirectory }

        do {
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var closed = false
            defer { if !closed { try? handle.close() } }
            var count: Int64 = 0
            while true {
                try assertActive(.beforeRead)
                let allowance = Int(min(Int64(chunkBytes), max(1, permit.expectedBytes - count)))
                guard let chunk = try response.read(allowance) else { break }
                guard !chunk.isEmpty, chunk.count <= allowance,
                      Int64(chunk.count) <= permit.expectedBytes - count else { throw Rejection.invalidChunk }
                try assertActive(.beforeWrite)
                try handle.write(contentsOf: chunk)
                count += Int64(chunk.count)
            }
            guard count == permit.expectedBytes else { throw Rejection.incomplete }
            try assertActive(.beforeVerification)
            try handle.synchronize()
            try handle.close()
            closed = true
        }

        let lease = try BoltModelStageVerifier.openVerified(directory: directory, leaf: leaf, permit: permit)
        try assertActive(.beforeReceipt)
        let receipt = Receipt(artifactID: entry.id, byteCount: permit.expectedBytes, directory: directory, lease: lease)
        transferred = true
        return receipt
    }

    private static func makePrivateDirectory(in root: URL) throws -> URL {
        var info = stat()
        guard root.isFileURL, root.host == nil || root.host == "", !root.path.utf8.contains(0),
              root.path.withCString({ lstat($0, &info) }) == 0,
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              info.st_uid == geteuid(), info.st_mode & 0o022 == 0 else {
            throw Rejection.unsafeDirectory
        }
        let directory = root.appendingPathComponent(".bolt-download-test-" + UUID().uuidString, isDirectory: true)
        guard directory.path.withCString({ mkdir($0, mode_t(0o700)) }) == 0 else {
            throw Rejection.unsafeDirectory
        }
        return directory
    }
}
