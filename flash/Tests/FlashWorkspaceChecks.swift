import Foundation

@main
struct FlashWorkspaceChecks {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("flash-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FlashWorkspaceStore(folder: folder)
        let empty = try store.load()
        precondition(empty.isEmpty)
        var row = try FlashWorkspaceItem.create("  Verify pipe measurements  ")
        try store.save([row])
        let restored = try FlashWorkspaceStore(folder: folder).load()
        precondition(restored == [row] && row.title == "Verify pipe measurements")
        row.isComplete = true
        row.title = try FlashWorkspaceItem.validatedTitle("Measure shutoff valve")
        try store.save([row])
        let finished = try FlashWorkspaceStore(folder: folder).load()
        precondition(finished == [row])
        do {
            _ = try FlashWorkspaceItem.validatedTitle(" ")
            preconditionFailure("accepted empty task")
        } catch FlashWorkspaceError.invalidTitle {}
        let damaged = Data("{not JSON".utf8)
        let file = folder.appendingPathComponent("workspace-v1.json")
        try damaged.write(to: file)
        do {
            try store.save([row])
            preconditionFailure("replaced damaged workspace")
        } catch FlashWorkspaceError.unreadable {}
        let unchanged = try Data(contentsOf: file)
        precondition(unchanged == damaged)
        print("PASS FLASH durable task save, edits, completion, validation and corrupt-store preservation")
    }
}
