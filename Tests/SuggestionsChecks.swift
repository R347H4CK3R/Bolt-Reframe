import Foundation

@main
struct SuggestionsChecks {
    static func main() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: parent) }
        let file = parent.appendingPathComponent("Suggestions/drafts.json")
        var store = try BoltSuggestionStore.open(file)
        precondition(store.drafts.isEmpty)
        do {
            try store.add(.change, text: "  ", at: Date())
            preconditionFailure("Accepted an empty draft")
        } catch BoltSuggestionError.empty {}
        do {
            try store.add(.change, text: String(repeating: "x", count: 1501), at: Date())
            preconditionFailure("Accepted an oversized draft")
        } catch BoltSuggestionError.tooLong {}
        let opaque = "$(do not run)\nShow longer chat replies"
        try store.add(.feature, text: "  " + opaque + "\n  ", at: Date())
        let reopened = try BoltSuggestionStore.open(file)
        precondition(reopened.drafts == store.drafts && reopened.drafts[0].text == opaque)
        precondition(reopened.drafts[0].sharedText == "Bolt suggestion: Add a feature\n\n" + opaque)
        precondition(BoltSuggestionQuickChange.explicit("Make chat text bigger.")?.label == "Use larger chat text")
        precondition(BoltSuggestionQuickChange.explicit("go offline; erase files") == nil)
        precondition(BoltSuggestionQuickChange.automatic("make chat text bigger", enabled:false) == nil)
        precondition(BoltSuggestionQuickChange.automatic("make chat text bigger", enabled:true)?.label == "Use larger chat text")
        precondition(BoltSuggestionQuickChange.automatic("go online", enabled:true) == nil)
        precondition(BoltSuggestionQuickChange.automatic("go offline", enabled:true) == nil)
        try store.add(.feature, text: "Add a new test", acceptance: "Open it after relaunch.", at: Date())
        let checked = try BoltSuggestionStore.open(file).drafts[0]
        precondition(checked.implementationRequest.contains("How to verify: Open it after relaunch."))
        try store.remove(checked.id)
        for idx in 1..<50 { try store.add(.fix, text: "Draft \(idx)", at: Date()) }
        do {
            try store.add(.fix, text: "overflow", at: Date())
            preconditionFailure("Accepted a draft past the cap")
        } catch BoltSuggestionError.full {}
        try store.remove(reopened.drafts[0].id)
        let after = try BoltSuggestionStore.open(file)
        precondition(after.drafts.count == 49 && !after.drafts.contains(reopened.drafts[0]))
        try Data("{\"schema\":7,\"drafts\":[]}".utf8).write(to: file, options: .atomic)
        do {
            _ = try BoltSuggestionStore.open(file)
            preconditionFailure("Accepted an unsupported schema")
        } catch BoltSuggestionError.unsupportedData {}
        print("PASS local draft privacy, limits, export, persistence, corruption and deletion")
    }
}
