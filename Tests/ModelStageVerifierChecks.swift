import Foundation
import Darwin

@main
struct ModelStageVerifierChecks {
    static func main() throws {
        let length = 1_048_576
        let hash = "6d7e34e521a5729915e64ef3fd29284fd85c044483b7ef6fad2fad504fdd8065"
        let badHeaderHash = "5645dd391c863b496c07c9ca84b57dab0860b2a60ce7ed004169f0a56abe382b"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = dir.appendingPathComponent("model.gguf")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        func auth(_ sha: String) throws -> BoltModelCatalogPolicy.Permit {
            let rev = String(repeating: "a", count: 40)
            let host = "https://huggingface.co/fixture/Model"
            let json: [String: Any] = [
                "id":"fixture-model", "title":"Fixture", "summary":"Synthetic file, not a real model",
                "family":"smollm2", "quantization":"Q4_K_M", "license":"Apache-2.0",
                "revision":rev, "publisher":"fixture", "repository":"Model", "filename":"model.gguf",
                "sha256":sha, "byteCount":length, "estimatedMemoryBytes":2_097_152, "contextTokens":2048,
                "downloadURL":"\(host)/resolve/\(rev)/model.gguf",
                "licenseURL":"\(host)/blob/\(rev)/LICENSE"
            ]
            let entry = try BoltModelCatalogPolicy.loadReviewedCatalog(JSONSerialization.data(withJSONObject:[json]))[0]
            return try BoltModelCatalogPolicy.authorize(entry, approved:entry.consentIdentity,
                capacity:.init(freeStorageBytes:500_000_000, availableMemoryBytes:10_000_000))
        }
        let permit = try auth(hash)
        let header = Data([71,71,85,70,3,0,0,0])
        var bytes = Data(repeating:0, count:length)
        bytes.replaceSubrange(0..<8, with:header)
        func stage(_ data: Data) throws { try data.write(to:file, options:.atomic) }
        func verify(_ leaf:String = "model.gguf") throws -> BoltModelStageVerifier.Lease {
            try BoltModelStageVerifier.openVerified(directory:dir, leaf:leaf, permit:permit)
        }
        var checks = 0
        func reject(_ label: String, _ run:() throws -> Void) {
            do {try run(); preconditionFailure("Accepted \(label)")} catch { checks += 1 }
        }
        try stage(bytes)
        let good = try verify()
        var sink = Data()
        try good.copyToUnpublishedSink { sink.append($0) }
        precondition(sink == bytes, "copies exact staged bytes")
        checks += 1

        reject("traversal") { _ = try verify("../model.gguf") }
        reject("absolute path") { _ = try verify(file.path) }
        let link = dir.appendingPathComponent("link.gguf")
        try FileManager.default.createSymbolicLink(at:link, withDestinationURL:file)
        reject("symlink") { _ = try verify("link.gguf") }
        let directory = dir.appendingPathComponent("directory.gguf")
        try FileManager.default.createDirectory(at:directory, withIntermediateDirectories:false)
        reject("directory") { _ = try verify("directory.gguf") }
        let fifo = dir.appendingPathComponent("fifo.gguf")
        precondition(mkfifo(fifo.path, 0o600) == 0)
        reject("FIFO") { _ = try verify("fifo.gguf") }
        let hardlink = dir.appendingPathComponent("hardlink.gguf")
        try FileManager.default.linkItem(at:file, to:hardlink)
        reject("hardlink") { _ = try verify() }
        try FileManager.default.removeItem(at:hardlink)

        try stage(Data(bytes.dropLast()))
        reject("truncation") { _ = try verify() }
        var tampered = bytes; tampered[length-1] = 1
        try stage(tampered)
        reject("wrong hash") { _ = try verify() }
        var bad = bytes; bad[4] = 4
        try stage(bad)
        reject("unsupported GGUF header with authentic digest") {
            _ = try BoltModelStageVerifier.openVerified(directory:dir, leaf:"model.gguf", permit:auth(badHeaderHash))
        }
        try stage(bytes)
        let replaced = try verify()
        try stage(bytes)
        reject("same content but new inode after verification") { try replaced.copyToUnpublishedSink { _ in } }
        let altered = try verify()
        let writer = try FileHandle(forWritingTo:file)
        try writer.seek(toOffset:UInt64(length-1)); try writer.write(contentsOf:Data([42])); try writer.close()
        reject("same-size modification after verification") { try altered.copyToUnpublishedSink { _ in } }
        try stage(bytes)
        let during = try verify()
        var first = true
        reject("replacement from sink callback before return") {
            try during.copyToUnpublishedSink { _ in
                if first {first=false; try stage(bytes)}
            }
        }
        let editedDuring = try verify()
        first = true
        reject("in-place modification during sink callback before return") {
            try editedDuring.copyToUnpublishedSink { _ in
                if first {
                    first=false
                    let h = try FileHandle(forWritingTo:file)
                    try h.seek(toOffset:UInt64(length-1)); try h.write(contentsOf:Data([9])); try h.close()
                }
            }
        }
        print("PASS: \(checks) physical staged-file verification checks")
    }
}
