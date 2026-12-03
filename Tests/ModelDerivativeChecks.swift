import Foundation

@main
struct ModelDerivativeChecks {
    typealias R = BoltModelRecommendation
    typealias C = BoltModelCatalogPolicy

    static func main() throws {
        let stockSHA = "3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597"
        let packedSHA = "430e67300a501e31fa0a1a7d458d271c119c20ff2f35e92428619b72d2b6f018"
        let stockCount: Int64 = 2_497_281_120
        let packedCount: Int64 = 2_497_282_720
        let rev = "18727206c51467496bfba014368bd0a30e97f411"
        let filename = "Qwen3-4B-Instruct-2507-Q4_K_M.gguf"
        let source = "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF"
        let notice = "https://huggingface.co/Qwen/Qwen3-4B-Instruct-2507/blob/1b4199c4f36b0cef378bfb12390c18780c18af4c/LICENSE"
        let row: [String: Any] = [
            "id":"bolt-legacy-qwen", "title":"Qwen3 4B Instruct", "summary":"Synthetic policy test, no weights",
            "family":"qwen3", "quantization":"Q4_K_M", "license":"Apache-2.0",
            "revision":rev, "publisher":"unsloth", "repository":"Qwen3-4B-Instruct-2507-GGUF",
            "filename":filename, "sha256":stockSHA, "byteCount":stockCount,
            "estimatedMemoryBytes":4_000_000_000 as Int64, "contextTokens":8192,
            "downloadURL":"\(source)/resolve/\(rev)/\(filename)", "licenseURL":notice
        ]
        func entry(_ overrides: [String:Any] = [:]) throws -> C.Entry {
            let data = try JSONSerialization.data(withJSONObject:[row.merging(overrides){_,b in b}])
            return try C.loadReviewedCatalog(data)[0]
        }
        var checks = 0
        func reject(_ label:String, _ body: () throws -> Void) {
            do { try body(); preconditionFailure("accepted \(label)") } catch { checks += 1 }
        }
        let start = try entry()
        let stock = R.ArtifactIdentity(catalog:start)
        let packed = R.ArtifactIdentity(id:stock.id, revision:rev, sha256:packedSHA, byteCount:packedCount)
        func model(_ r:R.ArtifactIdentity?, catalog:C.Entry?=nil) -> R.Installed {
            .init(catalog:catalog ?? start, receipt:r, capabilities:[.text])
        }
        func check(_ label:String, _ models:[R.Installed], _ mode:R.Mode, _ target:Result<R.ArtifactIdentity,R.Failure>) {
            let a = R.recommend(in:models, mode:mode,
                requirements:.init(memoryBudgetBytes:5_000_000_000,contextTokens:1024,capabilities:[.text]))
            switch (a,target) {
            case let (.success(x),.success(y)): precondition(x == y,label)
            case let (.failure(x),.failure(y)): precondition(x == y,label)
            default: preconditionFailure(label)
            }
            checks += 1
        }
        let auto = R.Mode.automatic(.memorySaver)
        check("unchanged stock eligible", [model(stock)], auto, .success(stock))
        check("return actual packed digest and bytes", [model(packed)], auto, .success(packed))
        check("cannot substitute packed for locked stock", [model(packed)], .manualLocked(stock), .failure(.lockedIdentityChanged))
        check("cannot substitute stock for locked packed", [model(stock)], .manualLocked(packed), .failure(.lockedIdentityChanged))
        check("can lock exact installed packed bytes", [model(packed)], .manualLocked(packed), .success(packed))
        check("packed receipt is required", [model(nil)], .manualLocked(packed), .failure(.lockedIneligible(.missingReceipt)))
        let wrongSize = R.ArtifactIdentity(id:stock.id, revision:rev, sha256:packedSHA, byteCount:stockCount)
        let wrongHash = R.ArtifactIdentity(id:stock.id, revision:rev, sha256:stockSHA, byteCount:packedCount)
        check("reject packed hash with stock size", [model(wrongSize)], auto, .failure(.noEligibleInstalled))
        check("reject stock hash with packed size", [model(wrongHash)], auto, .failure(.noEligibleInstalled))
        let otherRev = String(repeating:"e",count:40)
        let unrelated = try entry(["revision":otherRev,
            "downloadURL":"\(source)/resolve/\(otherRev)/\(filename)", "licenseURL":"\(source)/blob/\(otherRev)/LICENSE"])
        let forgedForOtherRevision = R.ArtifactIdentity(id:stock.id,revision:otherRev,sha256:packedSHA,byteCount:packedCount)
        check("exact digest not a derivative of another source revision", [model(forgedForOtherRevision,catalog:unrelated)], auto, .failure(.noEligibleInstalled))
        reject("generic first-party notice bypass") { _ = try entry(["revision":otherRev, "downloadURL":"\(source)/resolve/\(otherRev)/\(filename)"]) }
        reject("dynamic notice") { _ = try entry(["licenseURL":"https://huggingface.co/Qwen/Qwen3-4B-Instruct-2507/blob/main/LICENSE"]) }
        reject("unreviewed same-repo notice for exact pin") { _ = try entry(["licenseURL":"\(source)/blob/\(rev)/LICENSE"]) }
        reject("manifest-defined derivatives") { _ = try entry(["installedSHA256":packedSHA]) }
        let p = try C.authorize(start, approved:start.consentIdentity,
            capacity:.init(freeStorageBytes:8_000_000_000,availableMemoryBytes:5_000_000_000))
        let header = Data([71,71,85,70,3,0,0,0])
        try C.verify(p, measuredBytes:stockCount, measuredSHA256:stockSHA, header:header)
        checks += 1
        reject("packed file at stock download gate") { try C.verify(p,measuredBytes:packedCount,measuredSHA256:packedSHA,header:header) }
        reject("packed hash at stock download gate") { try C.verify(p,measuredBytes:stockCount,measuredSHA256:packedSHA,header:header) }
        print("PASS: \(checks) exact stock/derivative policy checks")
    }
}
