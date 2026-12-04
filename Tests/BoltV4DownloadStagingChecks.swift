import Darwin
import Foundation
import CryptoKit

private enum FixtureError: Error { case failure }

@main
struct BoltV4DownloadStagingChecks {
    typealias S = BoltV4DownloadStaging

    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { print("FAIL: " + message); throw FixtureError.failure }
    }

    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let existing = root.appendingPathComponent("OfflineModel.gguf")
        let sentinel = Data("current model untouched".utf8)
        try sentinel.write(to: existing)

        var bytes = Data([71, 71, 85, 70, 3, 0, 0, 0])
        bytes.append(Data(repeating: 0x5a, count: Int(BoltModelCatalogPolicy.minimumBytes) - bytes.count))
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let rev = String(repeating: "a", count: 40)
        let origin = "https://huggingface.co/fixture/model"
        let json: [String: Any] = [
            "id": "fixture", "title": "Fixture", "summary": "Generated test data, not model weights.",
            "family": "qwen3", "quantization": "Q4_K_M", "license": "Apache-2.0",
            "revision": rev, "publisher": "fixture", "repository": "model", "filename": "fixture.gguf",
            "sha256": digest, "byteCount": bytes.count, "estimatedMemoryBytes": bytes.count,
            "contextTokens": 512, "downloadURL": "\(origin)/resolve/\(rev)/fixture.gguf",
            "licenseURL": "\(origin)/blob/\(rev)/LICENSE"
        ]
        let entry = try BoltModelCatalogPolicy.loadReviewedCatalog(JSONSerialization.data(withJSONObject: [json]))[0]
        let capacity = BoltModelCatalogPolicy.Capacity(freeStorageBytes: 10_000_000_000,
                                                       availableMemoryBytes: 5_000_000_000)
        let generation = UUID()
        let ready = S.State(foreground: true, online: true, generation: generation)
        var calls = 0

        func attempt(approved: String?, checkpoint: S.Checkpoint? = nil, state: S.State? = nil,
                     cancel: S.Checkpoint? = nil, redirect: Bool = false, status: Int = 200,
                     wrongURL: Bool = false, length: Int64? = nil, codec: String? = nil,
                     payload: Data? = nil, oversizedChunk: Bool = false) throws -> S.Receipt {
            try S.stage(entry: entry, approved: approved, capacity: capacity, expectedGeneration: generation,
                        appOwnedRoot: root, current: { mark in
                if cancel == mark { throw CancellationError() }
                return checkpoint == mark ? state ?? ready : ready
            }, open: { url in
                calls += 1
                var offset = 0
                let data = payload ?? bytes
                return S.Response(url: wrongURL ? URL(string: "https://example.org/wrong")! : url,
                                  status: status, redirected: redirect, contentEncoding: codec,
                                  contentLength: length ?? Int64(bytes.count), read: { max in
                    guard offset < data.count else { return nil }
                    let end = min(data.count, offset + (oversizedChunk ? max + 1 : max))
                    defer { offset = end }
                    return data.subdata(in: offset..<end)
                })
            })
        }
        func reject(_ label: String, _ run: () throws -> S.Receipt) throws {
            do { _ = try run() } catch {
                let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
                try check(files == ["OfflineModel.gguf"], "stage cleanup: " + label)
                return
            }
            throw FixtureError.failure
        }

        try reject("missing consent") { try attempt(approved: nil) }
        try reject("wrong consent") { try attempt(approved: "unrelated") }
        try reject("background") {
            try attempt(approved: entry.consentIdentity, checkpoint: .beforeRequest,
                        state: S.State(foreground: false, online: true, generation: generation))
        }
        try reject("Offline initially") {
            try attempt(approved: entry.consentIdentity, checkpoint: .beforeRequest,
                        state: S.State(foreground: true, online: false, generation: generation))
        }
        try check(calls == 0, "no injected request before consent and gate")
        try reject("redirect") { try attempt(approved: entry.consentIdentity, redirect: true) }
        try reject("wrong URL") { try attempt(approved: entry.consentIdentity, wrongURL: true) }
        try reject("wrong HTTP status") { try attempt(approved: entry.consentIdentity, status: 206) }
        try reject("wrong length") { try attempt(approved: entry.consentIdentity, length: -1) }
        try reject("wrong encoding") { try attempt(approved: entry.consentIdentity, codec: "gzip") }
        try reject("short stream") { try attempt(approved: entry.consentIdentity, payload: Data(bytes.dropLast())) }
        try reject("surplus stream") { try attempt(approved: entry.consentIdentity, payload: bytes + Data([1])) }
        try reject("oversize chunk") { try attempt(approved: entry.consentIdentity, oversizedChunk: true) }
        var corrupted = bytes; corrupted[8] ^= 1
        try reject("wrong SHA") { try attempt(approved: entry.consentIdentity, payload: corrupted) }
        try reject("Offline during stream") {
            try attempt(approved: entry.consentIdentity, checkpoint: .beforeWrite,
                        state: S.State(foreground: true, online: false, generation: generation))
        }
        try reject("stale generation before exposure") {
            try attempt(approved: entry.consentIdentity, checkpoint: .beforeReceipt,
                        state: S.State(foreground: true, online: true, generation: UUID()))
        }
        try reject("cancel during stream") { try attempt(approved: entry.consentIdentity, cancel: .beforeWrite) }
        try reject("cancel before exposure") { try attempt(approved: entry.consentIdentity, cancel: .beforeReceipt) }
        var receipt: S.Receipt? = try attempt(approved: entry.consentIdentity)
        try check(receipt?.byteCount == Int64(bytes.count), "exact successful non-active receipt")
        try check(receipt?.artifactID == entry.id, "receipt identifies permitted artifact")
        let dirs = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        let stage = dirs.filter { $0.lastPathComponent.hasPrefix(".bolt-download-test-") }
        try check(stage.count == 1, "one private receipt directory")
        let mode = try FileManager.default.attributesOfItem(atPath: stage[0].path)[.posixPermissions] as? NSNumber
        try check(mode?.intValue == 0o700, "private stage directory")
        let stored = try Data(contentsOf: existing)
        try check(stored == sentinel, "active path unchanged")
        let stagedFile = stage[0].appendingPathComponent("pending.gguf")
        let stagedMode = try FileManager.default.attributesOfItem(atPath: stagedFile.path)[.posixPermissions] as? NSNumber
        try check(stagedMode?.intValue == 0o600, "private stage file")
        receipt = nil
        try check(!FileManager.default.fileExists(atPath: stagedFile.path), "receipt lifetime cleanup")
        print("PASS: consent, foreground, exact URL/status/encoding/length/hash, streaming limits, cancellation, private receipt")
    }
}
