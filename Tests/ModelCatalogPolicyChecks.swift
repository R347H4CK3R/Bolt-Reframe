import Foundation

@main
struct ModelCatalogPolicyChecks {
    static func main() throws {
        let revision = String(repeating: "a", count: 40)
        let sha = String(repeating: "b", count: 64)
        let root = "https://huggingface.co/fixture/Model"
        let valid: [String: Any] = [
            "id":"fixture-model", "title":"Fixture Model", "summary":"Test model for local reasoning",
            "family":"smollm2", "quantization":"Q4_K_M", "license":"Apache-2.0",
            "revision":revision, "publisher":"fixture", "repository":"Model",
            "filename":"model-q4.gguf", "sha256":sha, "byteCount":1_048_576,
            "estimatedMemoryBytes":2_097_152, "contextTokens":2048,
            "downloadURL":"\(root)/resolve/\(revision)/model-q4.gguf",
            "licenseURL":"\(root)/blob/\(revision)/LICENSE"
        ]
        func raw(_ overrides: [String: Any] = [:]) throws -> Data {
            try JSONSerialization.data(withJSONObject:[valid.merging(overrides){_, new in new}])
        }
        var checks = 0
        func expect(_ truth: @autoclosure () -> Bool, _ label: String) {
            precondition(truth(), label); checks += 1
        }
        func reject(_ label: String, _ run: () throws -> Void) {
            do { try run(); preconditionFailure("Accepted \(label)") }
            catch { checks += 1 }
        }
        let catalog = try BoltModelCatalogPolicy.loadReviewedCatalog(raw())
        let entry = catalog[0]
        expect(entry.matches("fixture Q4_k_m"), "query across title and quantization")
        expect(!entry.matches("fixture proprietary"), "all terms must match")
        for (key, value) in [
            ("unsignedTool", true as Any), ("license","gpl-3.0"), ("family","unrecognized"),
            ("quantization","Q1_X"), ("sha256","xyz"), ("sha256",String(repeating:"0",count:64)),
            ("byteCount",1_048_575), ("byteCount",2_700_000_001),
            ("estimatedMemoryBytes",1), ("contextTokens",64),
            ("downloadURL","http://huggingface.co/fixture/Model/resolve/\(revision)/model-q4.gguf"),
            ("downloadURL","https://huggingface.co.evil.test/fixture/Model/resolve/\(revision)/model-q4.gguf"),
            ("downloadURL","https://user:pass@huggingface.co/fixture/Model/resolve/\(revision)/model-q4.gguf"),
            ("downloadURL","\(root)/resolve/main/model-q4.gguf"),
            ("downloadURL","\(root)/resolve/\(revision)/model-q4.gguf?tracking=1"),
            ("licenseURL","\(root)/blob/main/LICENSE"), ("filename","../model-q4.gguf")
        ] {
            reject("bad \(key)") { _ = try BoltModelCatalogPolicy.loadReviewedCatalog(raw([key:value])) }
        }
        reject("duplicate artifact IDs") {
            _ = try BoltModelCatalogPolicy.loadReviewedCatalog(
                JSONSerialization.data(withJSONObject:[valid,valid]))
        }
        let ok = BoltModelCatalogPolicy.Capacity(freeStorageBytes:1_000_000_000, availableMemoryBytes:8_000_000)
        reject("no explicit consent") { _ = try BoltModelCatalogPolicy.authorize(entry, approved:"", capacity:ok) }
        reject("altered hash bearing another consent") {
            let changed = try BoltModelCatalogPolicy.loadReviewedCatalog(raw(["sha256":String(repeating:"c",count:64)]))[0]
            _ = try BoltModelCatalogPolicy.authorize(changed, approved:entry.consentIdentity, capacity:ok)
        }
        reject("insufficient storage") {
            _ = try BoltModelCatalogPolicy.authorize(entry, approved:entry.consentIdentity,
                capacity:.init(freeStorageBytes:100, availableMemoryBytes:8_000_000))
        }
        reject("insufficient RAM") {
            _ = try BoltModelCatalogPolicy.authorize(entry, approved:entry.consentIdentity,
                capacity:.init(freeStorageBytes:1_000_000_000, availableMemoryBytes:100))
        }
        let permit = try BoltModelCatalogPolicy.authorize(entry, approved:entry.consentIdentity, capacity:ok)
        expect(permit.url.absoluteString == (valid["downloadURL"] as? String), "authorized URL")
        let prefix = Data([71,71,85,70,3,0,0,0])
        try BoltModelCatalogPolicy.verify(permit, measuredBytes:1_048_576, measuredSHA256:sha, header:prefix)
        checks += 1
        reject("hash mismatch") {
            try BoltModelCatalogPolicy.verify(permit, measuredBytes:1_048_576,
                measuredSHA256:String(repeating:"c",count:64), header:prefix)
        }
        reject("truncation") {
            try BoltModelCatalogPolicy.verify(permit, measuredBytes:1_048_575, measuredSHA256:sha, header:prefix)
        }
        reject("unsupported GGUF") {
            try BoltModelCatalogPolicy.verify(permit, measuredBytes:1_048_576, measuredSHA256:sha,
                header:Data([71,71,85,70,4,0,0,0]))
        }
        print("PASS: \(checks) model catalog policy checks")
    }
}
