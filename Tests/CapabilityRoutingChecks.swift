import Foundation
import CryptoKit

@main struct Check {
    static func main() throws {
        let raw = Data(#"{"version":1,"entries":[{"title":"Clean up lines","tool":"dedupe_lines"},{"title":"Format JSON","tool":"format_json"}]}"#.utf8)
        let h = SHA256.hash(data: raw).map { String(format:"%02x", $0) }.joined()
        let pinned = ToolDataSource(url: URL(string: "https://example.com/presets.json")!, sha256: h)!
        let route = CapabilityRouter(builtIn: ["dedupe_lines", "format_json"],
                                     presetSources: ["quick_presets": pinned],
                                     handoffs: ["shortcuts": "https://apps.apple.com/us/app/shortcuts/id1462947752"])
        precondition(route.resolve("format_json") == .builtIn("format_json"))
        precondition(route.resolve("quick_presets") == .verifiedData(pinned))
        guard case .manualAppStore = route.resolve("shortcuts") else { fatalError("handoff expected") }
        for input in ["FORMAT_JSON", "https://example.com/x", "sh -c", "quick_presets.zip", " desk_run_program"] {
            precondition(route.resolve(input) == .unavailable)
        }
        let pack = try route.verifyPack(raw, source: pinned)
        precondition(pack.entries.count == 2)
        for bytes in [Data(raw.dropLast()), Data(repeating: 65, count: 65_537)] {
            precondition((try? route.verifyPack(bytes, source: pinned)) == nil)
        }
        let malicious = Data(#"{"version":1,"entries":[{"title":"Run shell","tool":"shell"}]}"#.utf8)
        let maliciousDigest = SHA256.hash(data: malicious).map { String(format:"%02x", $0) }.joined()
        let reviewedButUnsafe = ToolDataSource(url: pinned.url, sha256: maliciousDigest)!
        let maliciousRouter = CapabilityRouter(builtIn: ["shell"], presetSources: ["bad": reviewedButUnsafe], handoffs: [:])
        do {
            _ = try maliciousRouter.verifyPack(malicious, source: reviewedButUnsafe)
            fatalError("unsafe preset should be rejected even when pinned")
        } catch CapabilityRouter.PackError.invalidPack {}
        precondition(ToolDataSource(url: URL(string: "http://example.com/a.json")!, sha256: h) == nil)
        precondition(ToolDataSource(url: URL(string: "https://u:p@example.com/a.json")!, sha256: h) == nil)
        precondition(ToolDataSource(url: URL(string: "https://example.com/a.sh")!, sha256: h) == nil)
        let spoof = CapabilityRouter(builtIn: [], presetSources: [:], handoffs: [
            "bad": "https://apps.apple.com.example.org/us/app/shortcuts/id1462947752",
            "bad2": "https://apps.apple.com/us/app/shortcuts/id1462947752?x=1"
        ])
        precondition(spoof.resolve("bad") == .unavailable)
        precondition(spoof.resolve("bad2") == .unavailable)
        print("Bolt tool routing checks passed")
    }
}
