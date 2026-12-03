import Foundation
import Darwin
import CryptoKit

/// Verify a completed artifact in an app-owned staging directory. Not a network/download API.
/// The caller must choose a trusted, app-local directory (including its ancestors), not an external URL.
enum BoltModelStageVerifier {
    enum VerificationError: Error, Equatable {
        case invalidStageName, untrustedDirectory, unreadableStage, unsupportedFile
        case wrongLength, changedStage, failedRead, busy
    }

    private struct Snapshot: Equatable {
        let device: dev_t
        let inode: ino_t
        let mode: mode_t
        let owner: uid_t
        let links: nlink_t
        let bytes: Int64
        let modifiedSeconds: Int64
        let modifiedNanos: Int64
        let changedSeconds: Int64
        let changedNanos: Int64

        init(_ value: stat) {
            device = value.st_dev
            inode = value.st_ino
            mode = value.st_mode
            owner = value.st_uid
            links = value.st_nlink
            bytes = Int64(value.st_size)
            modifiedSeconds = Int64(value.st_mtimespec.tv_sec)
            modifiedNanos = Int64(value.st_mtimespec.tv_nsec)
            changedSeconds = Int64(value.st_ctimespec.tv_sec)
            changedNanos = Int64(value.st_ctimespec.tv_nsec)
        }

        var kind: mode_t { mode & mode_t(S_IFMT) }
        var appOwned: Bool { owner == geteuid() && (mode & 0o022) == 0 }
        func sameInode(as other: Self) -> Bool { device == other.device && inode == other.inode }
    }

    /// Only the retained open inode is authorized. No checked pathname or caller-supplied digest escapes.
    /// The sink must write to its own unpublished, app-private stage; discard it on *any* error.
    /// Finalizing the sink or atomically publishing its contents is only valid after this method returns.
    final class Lease {
        private let directoryPath: String
        private let leaf: String
        private let directoryFD: Int32
        private let fileFD: Int32
        private let directoryIdentity: Snapshot
        private let original: Snapshot
        private let permit: BoltModelCatalogPolicy.Permit
        private let lock = NSLock()
        private var copying = false

        private init(directoryPath: String, leaf: String, directoryFD: Int32, fileFD: Int32,
                     directoryIdentity: Snapshot, original: Snapshot, permit: BoltModelCatalogPolicy.Permit) {
            self.directoryPath = directoryPath
            self.leaf = leaf
            self.directoryFD = directoryFD
            self.fileFD = fileFD
            self.directoryIdentity = directoryIdentity
            self.original = original
            self.permit = permit
        }

        deinit {
            _ = close(fileFD)
            _ = close(directoryFD)
        }

        func copyToUnpublishedSink(_ emit: (Data) throws -> Void) throws {
            lock.lock()
            guard !copying else { lock.unlock(); throw VerificationError.busy }
            copying = true
            lock.unlock()
            defer {
                lock.lock()
                copying = false
                lock.unlock()
            }
            try scan(emit)
        }

        private func checkIdentity() throws {
            var directory = stat()
            var entry = stat()
            var opened = stat()
            guard directoryPath.withCString({ lstat($0, &directory) }) == 0,
                  Snapshot(directory).sameInode(as: directoryIdentity),
                  Snapshot(directory).kind == mode_t(S_IFDIR), Snapshot(directory).appOwned,
                  leaf.withCString({ fstatat(directoryFD, $0, &entry, AT_SYMLINK_NOFOLLOW) }) == 0,
                  fstat(fileFD, &opened) == 0,
                  Snapshot(entry) == original, Snapshot(opened) == original else {
                throw VerificationError.changedStage
            }
        }

        private func scan(_ emit: (Data) throws -> Void) throws {
            try checkIdentity()
            var count: Int64 = 0
            var digest = SHA256()
            var header = Data()
            var buffer = [UInt8](repeating: 0, count: 256 * 1024)
            while count < permit.expectedBytes {
                let limit = Int(min(Int64(buffer.count), permit.expectedBytes - count))
                let size = buffer.withUnsafeMutableBytes {
                    pread(fileFD, $0.baseAddress, limit, off_t(count))
                }
                if size < 0, errno == EINTR { continue }
                guard size >= 0 else { throw VerificationError.failedRead }
                guard size > 0, size <= limit else { throw VerificationError.wrongLength }
                count += Int64(size)
                let block = Data(buffer.prefix(size))
                digest.update(data: block)
                if header.count < 8 { header.append(contentsOf: block.prefix(8 - header.count)) }
                try emit(block)
            }
            // The exact permitted length bounds all reads; fstat catches growth without a larger read.
            try checkIdentity()
            let fingerprint = digest.finalize().map { String(format: "%02x", $0) }.joined()
            try BoltModelCatalogPolicy.verify(permit, measuredBytes: count, measuredSHA256: fingerprint, header: header)
        }

        fileprivate static func create(directory: URL, leaf: String,
                                       permit: BoltModelCatalogPolicy.Permit) throws -> Lease {
            guard directory.isFileURL, directory.host == nil || directory.host == "",
                  !directory.path.utf8.contains(0) else {
                throw VerificationError.untrustedDirectory
            }
            let path = directory.path
            let root = path.withCString { Darwin.open($0, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) }
            guard root >= 0 else { throw VerificationError.untrustedDirectory }
            var fd: Int32 = -1
            var transferred = false
            defer {
                if !transferred {
                    if fd >= 0 { _ = close(fd) }
                    _ = close(root)
                }
            }
            var value = stat()
            guard fstat(root, &value) == 0 else { throw VerificationError.untrustedDirectory }
            let directoryIdentity = Snapshot(value)
            guard directoryIdentity.kind == mode_t(S_IFDIR), directoryIdentity.appOwned else {
                throw VerificationError.untrustedDirectory
            }
            // Do not block on a FIFO before fstat can reject it. Never traverse or follow the leaf.
            fd = leaf.withCString { Darwin.openat(root, $0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
            guard fd >= 0 else { throw VerificationError.unreadableStage }
            guard fstat(fd, &value) == 0 else { throw VerificationError.unreadableStage }
            let original = Snapshot(value)
            guard original.kind == mode_t(S_IFREG), original.appOwned, original.links == 1 else {
                throw VerificationError.unsupportedFile
            }
            guard original.bytes == permit.expectedBytes,
                  (BoltModelCatalogPolicy.minimumBytes...BoltModelCatalogPolicy.maximumBytes).contains(original.bytes) else {
                throw VerificationError.wrongLength
            }
            let lease = Lease(directoryPath: path, leaf: leaf, directoryFD: root, fileFD: fd,
                              directoryIdentity: directoryIdentity, original: original, permit: permit)
            transferred = true
            try lease.scan { _ in }
            return lease
        }
    }

    static func openVerified(directory: URL, leaf: String, permit: BoltModelCatalogPolicy.Permit) throws -> Lease {
        let bytes = leaf.utf8
        guard bytes.count <= 255, leaf.hasSuffix(".gguf"), leaf.count > 5,
              bytes.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                 (97...122).contains($0) || $0 == 45 || $0 == 46 || $0 == 95 }) else {
            throw VerificationError.invalidStageName
        }
        return try Lease.create(directory: directory, leaf: leaf, permit: permit)
    }
}
