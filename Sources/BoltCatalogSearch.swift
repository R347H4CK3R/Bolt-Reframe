import Foundation

enum BoltCatalogSearch {
    enum Match: String, CaseIterable, Sendable {
        case quickText, shortcuts

        var title: String {
            switch self {
            case .quickText: "Quick Text Tools"
            case .shortcuts: "Apple Shortcuts"
            }
        }

        var tags: Set<String> {
            switch self {
            case .quickText: ["json", "markdown", "whitespace", "dedupe", "duplicates", "format", "prettify", "text", "slug", "lines", "headings"]
            case .shortcuts: ["shortcuts", "shortcut", "automation", "automate", "workflow"]
            }
        }

        fileprivate var priority: Int { self == .quickText ? 0 : 1 }
    }

    static func best(for request: String) -> Match? {
        guard request.utf8.count <= 2_048 else { return nil }
        let words = Set(request.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        let scored = Match.allCases.map { ($0, $0.tags.intersection(words).count) }
        return scored.filter { $0.1 > 0 }.sorted {
            $0.1 == $1.1 ? $0.0.priority < $1.0.priority : $0.1 > $1.1
        }.first?.0
    }
}
