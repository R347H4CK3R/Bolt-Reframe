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
        for _ in 0..<9 {
            try store.save(.init(id: UUID(), updated: Date(), entries: [
                .init(isUser: true, text: "A retained chat", sources: [])
            ]))
        }
        let corrupt = UUID()
        try Data("not JSON".utf8).write(to: folder.appendingPathComponent(corrupt.uuidString + ".json"))
        let first = try store.page(limit: 8)
        precondition(first.hasOlder)
        let all = try store.page(limit: 16)
        precondition(all.rows.count == 9 && !all.hasOlder)
        precondition(FileManager.default.fileExists(atPath: folder.appendingPathComponent(corrupt.uuidString + ".json").path))
        print("PASS chat history persistence, lookup privacy, deletion and corrupt-file pagination")
    }
}
