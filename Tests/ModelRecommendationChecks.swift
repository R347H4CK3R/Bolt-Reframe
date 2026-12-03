import Foundation

@main
struct ModelRecommendationChecks {
    typealias Policy = BoltModelRecommendation
    static func main() throws {
        let revision = String(repeating:"a",count:40)
        let hash = String(repeating:"b",count:64)
        func model(_ id:String, memory:Int64, context:Int, rev:String? = nil) throws -> BoltModelCatalogPolicy.Entry {
            let pin = rev ?? revision
            let root = "https://huggingface.co/fixture/Model"
            let row: [String:Any] = [
                "id":id, "title":"Fixture", "summary":"Offline recommendation QA",
                "family":"smollm2", "quantization":"Q4_K_M", "license":"Apache-2.0",
                "revision":pin, "publisher":"fixture", "repository":"Model", "filename":"fixture.gguf",
                "sha256":hash, "byteCount":1_048_576, "estimatedMemoryBytes":memory, "contextTokens":context,
                "downloadURL":"\(root)/resolve/\(pin)/fixture.gguf", "licenseURL":"\(root)/blob/\(pin)/LICENSE"
            ]
            return try BoltModelCatalogPolicy.loadReviewedCatalog(JSONSerialization.data(withJSONObject:[row]))[0]
        }
        func install(_ entry:BoltModelCatalogPolicy.Entry, _ capabilities:Set<Policy.Capability>) -> Policy.Installed {
            Policy.Installed(catalog:entry, receipt:Policy.ArtifactIdentity(catalog:entry), capabilities:capabilities)
        }
        let small = install(try model("small",memory:2_000_000,context:2_048), [.text])
        let large = install(try model("large",memory:4_000_000,context:8_192), [.text,.coding])
        let alternate = install(try model("alternate",memory:2_000_000,context:2_048), [.text])
        let stale = Policy.Installed(catalog:large.catalog, receipt:Policy.ArtifactIdentity(catalog:small.catalog), capabilities:[.text,.coding])
        let noReceipt = Policy.Installed(catalog:large.catalog, receipt:nil, capabilities:[.text,.coding])
        let untrustedRevision = install(try model("large",memory:4_000_000,context:8_192,rev:String(repeating:"c",count:40)), [.text,.coding])
        let smallID = Policy.ArtifactIdentity(catalog:small.catalog)
        let largeID = Policy.ArtifactIdentity(catalog:large.catalog)
        var count=0
        func check(_ label:String, _ inventory:[Policy.Installed], _ mode:Policy.Mode,
                   budget:Int64=5_000_000, context:Int=1_024, needs:Set<Policy.Capability>=[.text],
                   _ expected:Result<Policy.ArtifactIdentity,Policy.Failure>) {
            let request = Policy.Requirements(memoryBudgetBytes:budget, contextTokens:context, capabilities:needs)
            let actual = Policy.recommend(in:inventory, mode:mode, requirements:request)
            switch (actual, expected) {
            case let (.success(a), .success(b)): precondition(a == b, label)
            case let (.failure(a), .failure(b)): precondition(a == b, label)
            default: preconditionFailure(label)
            }
            count += 1
        }
        check("no network when empty", [], .automatic(.memorySaver), .failure(.noEligibleInstalled))
        check("memory-saver selects smaller", [large,small], .automatic(.memorySaver), .success(smallID))
        check("context-headroom prefers longer context", [small,large], .automatic(.contextHeadroom), .success(largeID))
        check("smaller ineligible for requested context", [small,large], .automatic(.memorySaver), context:4_096, .success(largeID))
        check("filters by audited capability", [small,large], .automatic(.memorySaver), needs:[.text,.coding], .success(largeID))
        check("never fabricates vision", [small,large], .automatic(.contextHeadroom), needs:[.vision], .failure(.noEligibleInstalled))
        check("lower memory budget", [large,small], .automatic(.contextHeadroom), budget:2_000_000, .success(smallID))
        check("insufficient memory altogether", [large,small], .automatic(.memorySaver), budget:1_999_999, .failure(.noEligibleInstalled))
        check("locked exact model", [large,small], .manualLocked(largeID), .success(largeID))
        check("manual failure never substitutes", [large,small], .manualLocked(largeID), budget:2_000_000, .failure(.lockedIneligible(.insufficientMemory)))
        check("manual capability failure never substitutes", [large,small], .manualLocked(smallID), needs:[.coding], .failure(.lockedIneligible(.missingCapabilities)))
        check("manual missing", [small], .manualLocked(largeID), .failure(.lockedNotInstalled))
        check("same ID cannot silently replace locked revision", [untrustedRevision,small], .manualLocked(largeID), .failure(.lockedIdentityChanged))
        check("missing receipt", [noReceipt,small], .manualLocked(largeID), .failure(.lockedIneligible(.missingReceipt)))
        check("bad receipt fallback forbidden", [stale,small], .manualLocked(largeID), .failure(.lockedIneligible(.receiptMismatch)))
        let wrongSize = Policy.Installed(catalog:large.catalog, receipt:.init(
            id:largeID.id, revision:largeID.revision, sha256:largeID.sha256,
            byteCount:largeID.byteCount-1), capabilities:[.text,.coding])
        let wrongDigest = Policy.Installed(catalog:large.catalog, receipt:.init(
            id:largeID.id, revision:largeID.revision, sha256:String(repeating:"d",count:64),
            byteCount:largeID.byteCount), capabilities:[.text,.coding])
        check("wrong measured byte count", [wrongSize,small], .manualLocked(largeID), .failure(.lockedIneligible(.receiptMismatch)))
        check("wrong measured digest", [wrongDigest,small], .manualLocked(largeID), .failure(.lockedIneligible(.receiptMismatch)))
        check("Auto does not choose a stale receipt", [stale], .automatic(.memorySaver), .failure(.noEligibleInstalled))
        check("duplicate IDs fail closed", [large,untrustedRevision], .automatic(.memorySaver), .failure(.ambiguousInventory))
        let alternateID = Policy.ArtifactIdentity(catalog:alternate.catalog)
        check("stable tie first order", [small,alternate], .automatic(.memorySaver), .success(alternateID))
        check("stable tie reversed order", [alternate,small], .automatic(.memorySaver), .success(alternateID))
        check("invalid context", [small], .automatic(.memorySaver), context:0, .failure(.invalidRequirements))
        print("PASS: \(count) offline recommendation checks")
    }
}
