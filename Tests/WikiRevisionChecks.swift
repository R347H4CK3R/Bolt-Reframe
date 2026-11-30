import Foundation

@main
struct Checks {
    static func main() throws {
        let url = try WikiRevision.metadataURL(pageID: 3901)
        let p = URLComponents(url: url, resolvingAgainstBaseURL: false)
        precondition(p?.host == "en.wikipedia.org" && p?.path == "/w/api.php" && p?.user == nil)
        let fields = Dictionary(uniqueKeysWithValues: p?.queryItems?.map { ($0.name, $0.value ?? "") } ?? [])
        precondition(fields == ["action":"query","format":"json","formatversion":"2","pageids":"3901","prop":"revisions","rvprop":"ids|timestamp","rvlimit":"1"])
        let base = """
        {"query":{"pages":[{"pageid":3901,"ns":0,"revisions":[{"revid":5,"timestamp":"2026-11-30T01:00:00Z"}]}]}}
        """
        let hit = try WikiRevision.decode(pageID: 3901, body:Data(base.utf8))
        precondition(hit.pageID == 3901 && hit.revisionID == 5)
        let invalid = [
            base.replacingOccurrences(of: "3901", with: "3902"),
            base.replacingOccurrences(of: "\"ns\":0", with: "\"ns\":1"),
            base.replacingOccurrences(of: "\"ns\":0", with: "\"ns\":0,\"missing\":true"),
            base.replacingOccurrences(of: "\"revid\":5", with: "\"revid\":0"),
            base.replacingOccurrences(of: "2026-11-30", with: "2026-02-30"),
            "{\"query\":{\"pages\":[]}}",
            String(repeating: " ", count: 32_769)
        ]
        for value in invalid {
            do {
                _ = try WikiRevision.decode(pageID: 3901, body: Data(value.utf8))
                fatalError("bad reply accepted")
            } catch {}
        }
        do { _ = try WikiRevision.metadataURL(pageID: 0); fatalError("bad page accepted") } catch {}
        print("PASS immutable public page request and strict revision parser")
    }
}
