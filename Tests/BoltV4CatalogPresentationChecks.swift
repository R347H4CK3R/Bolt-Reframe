import Foundation

@main
struct BoltV4CatalogPresentationChecks {
    static func main() throws {
        let revision = String(repeating: "a", count: 40)
        let root = "https://huggingface.co/fixture/Model"
        let fixture: [String: Any] = [
            "id": "fixture-model", "title": "Fixture Model", "summary": "Test model for local reasoning",
            "family": "smollm2", "quantization": "Q4_K_M", "license": "Apache-2.0",
            "revision": revision, "publisher": "fixture", "repository": "Model",
            "filename": "model-q4.gguf", "sha256": String(repeating: "b", count: 64),
            "byteCount": 1_048_576, "estimatedMemoryBytes": 2_097_152, "contextTokens": 2048,
            "downloadURL": "\(root)/resolve/\(revision)/model-q4.gguf", "licenseURL": "\(root)/blob/\(revision)/LICENSE"
        ]
        let data = try JSONSerialization.data(withJSONObject: [fixture])
        let unknown = try BoltV4CatalogPresentation(bundledData: data, freeStorageBytes: -1)
        let model = unknown.entries[0]
        precondition(unknown.matching(" \n ").count == 1)
        precondition(unknown.matching("Fixture  Q4_k_m  apache").count == 1)
        precondition(unknown.matching("Fixture undisclosed").isEmpty)
        precondition(unknown.matching(String(repeating: "é", count: 129)).isEmpty)
        precondition(unknown.storageStatus(for: model) == .unknown)
        precondition(unknown.memoryStatus(for: model) == .unknown)
        let reserve = 2 * model.byteCount + 128 * 1024 * 1024
        precondition(unknown.requiredImportStorage(for: model) == reserve)
        let low = try BoltV4CatalogPresentation(bundledData: data, freeStorageBytes: reserve - 1,
                                               availableMemoryBudgetBytes: model.estimatedMemoryBytes - 1)
        precondition(low.storageStatus(for: model) == .belowBudget)
        precondition(low.memoryStatus(for: model) == .belowBudget)
        let exact = try BoltV4CatalogPresentation(bundledData: data, freeStorageBytes: reserve,
                                                 availableMemoryBudgetBytes: model.estimatedMemoryBytes)
        precondition(exact.storageStatus(for: model) == .meetsEstimate)
        precondition(exact.memoryStatus(for: model) == .meetsEstimate)
        let empty = try BoltV4CatalogPresentation(bundledData: Data("[]".utf8))
        precondition(empty.entries.isEmpty && empty.matching("").isEmpty)
        let bad = try JSONSerialization.data(withJSONObject: [fixture, fixture])
        do {
            _ = try BoltV4CatalogPresentation(bundledData: bad)
            preconditionFailure("duplicate metadata reached the presentation")
        } catch BoltModelCatalogPolicy.PolicyError.duplicateID { }
        print("PASS local model catalog query, strict decoder and storage/memory estimate boundaries")
    }
}
