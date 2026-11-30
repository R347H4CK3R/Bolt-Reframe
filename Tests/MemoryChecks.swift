import Foundation

@main
struct MemoryChecks {
    static func main() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("BoltMemory-\(UUID())")
            .appendingPathComponent("memory.json")
        defer {try? FileManager.default.removeItem(at:file.deletingLastPathComponent())}
        let now = Date(timeIntervalSince1970:2_000_000)
        var memory = try BoltMemory.open(file)
        let note = try memory.remember("  Hose labels are in the shop.  ",now:now)
        precondition(tryLoadNote(file) == "Hose labels are in the shop.")
        precondition(memory.due(at:now).isEmpty)
        precondition(memory.relevant(to:"shop labels").map(\.id) == [note.id])
        precondition(memory.relevant(to:"astronomy").isEmpty)
        let key = PublicReleaseKey("Example/Project")!
        precondition(key == PublicReleaseKey("example/project"))
        precondition(PublicReleaseKey("https://example.com") == nil)
        precondition(PublicReleaseKey("example/../secret") == nil)
        try memory.follow(key,now:now)
        try memory.follow(key,now:now)
        precondition(memory.watches.count == 1 && memory.due(at:now) == [key])
        let url = URL(string:"https://github.com/example/project/releases/tag/v1")!
        try memory.record(key,tag:"v1",page:url,now:now)
        precondition(memory.due(at:now.addingTimeInterval(86_399)).isEmpty)
        precondition(memory.due(at:now.addingTimeInterval(86_400)) == [key])
        let again = now.addingTimeInterval(86_400)
        try memory.failed(key,now:again)
        precondition(memory.watches[0].tag == "v1" && memory.watches[0].checked == now)
        precondition(memory.due(at:again).isEmpty)
        do {
            try memory.record(key,tag:"v2",page:URL(string:"https://example.com/")!,now:again)
            preconditionFailure("Accepted untrusted evidence")
        } catch BoltMemoryError.invalidEvidence {}
        try memory.record(key,tag:"v1",page:url,now:again)
        precondition(memory.watches[0].changed == now)
        try memory.record(key,tag:"v2",page:URL(string:"https://github.com/example/project/releases/tag/v2")!,now:again)
        precondition(memory.watches[0].changed == again)
        var reopened = try BoltMemory.open(file)
        precondition(reopened.watches[0].tag == "v2")
        try reopened.remove(note.id)
        try reopened.unfollow(key)
        try reopened.record(key,tag:"v1",page:url,now:again)
        let empty = try BoltMemory.open(file)
        precondition(empty.notes.isEmpty && empty.watches.isEmpty)
        print("PASS persistent notes, relevance, source allowlist, cadence, freshness, and deletion")
    }
    private static func tryLoadNote(_ file:URL) -> String? {
        try? BoltMemory.open(file).notes.first?.text
    }
}
