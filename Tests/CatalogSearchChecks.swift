import Foundation

@main struct CatalogSearchChecks {
    static func main() {
        precondition(BoltCatalogSearch.best(for: "Can you format this JSON?") == .quickText)
        precondition(BoltCatalogSearch.best(for: "an automation workflow") == .shortcuts)
        precondition(BoltCatalogSearch.best(for: "clean markdown headings and duplicate lines") == .quickText)
        precondition(BoltCatalogSearch.best(for: "flight booking") == nil)
        precondition(BoltCatalogSearch.best(for: " ") == nil)
        precondition(BoltCatalogSearch.best(for: String(repeating: "json ", count: 500)) == nil)
        print("PASS catalog relevance, explicit handoff, no-match and oversized request")
    }
}
