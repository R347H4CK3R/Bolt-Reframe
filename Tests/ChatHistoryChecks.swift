import Foundation

@main
struct ChatHistoryChecks {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try BoltChatHistory(folder: folder)
        let id = UUID()
        try store.save(.init(id: id, updated: Date(), entries: [
            .init(isUser: true, text: "Copper pipe measures 18 inches", sources: []),
            .init(isUser: true, text: "Copper password is PRIVATE", sources: []),
            .init(isUser: false, text: "Copper pipe measures 99 inches", sources: []),
        ]))
        let restored = try BoltChatHistory(folder: folder)
        let rows = try restored.ids()
        precondition(rows == [id])
        let loaded = try restored.load(id)
        precondition(loaded?.entries.count == 3)
        precondition(restored.relevant(to: "copper pipe", excluding: UUID()) == ["Copper pipe measures 18 inches"])
        precondition(restored.relevant(to: "copper pipe", excluding: id).isEmpty)
        try restored.delete(id)
        let removed = try store.load(id)
        precondition(removed == nil)
        print("PASS chat history persistence, lookup privacy and deletion")
    }
}
