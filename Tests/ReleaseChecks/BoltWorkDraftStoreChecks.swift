import Foundation

@main struct BoltWorkDraftStoreChecks {
    static func main() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("BoltWorkCheck-" + UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let ordinary = folder.appendingPathComponent("ordinary-chat.json")
        let projects = folder.appendingPathComponent("saved-project.json")
        let ordinaryBytes = Data("synthetic ordinary chat stays distinct".utf8)
        let projectBytes = Data("synthetic saved project stays distinct".utf8)
        try ordinaryBytes.write(to: ordinary)
        try projectBytes.write(to: projects)
        let workPath = folder.appendingPathComponent("WorkDraft", isDirectory: true)
        let first = try BoltWorkDraftStore(directory: workPath)
        let empty = try first.load()
        precondition(empty == BoltTaskDraft() && !empty.hasContent)
        let actual = BoltTaskDraft(title: "Verify local Work", outcome: "Keep fields separate",
                                   details: "Draft that does not go to Chat\nSecond line", nextStep: "Open Projects manually")
        try first.save(actual)
        let reopened = try BoltWorkDraftStore(directory: workPath)
        let stored = try reopened.load()
        precondition(stored == actual)
        let keptChat = try Data(contentsOf: ordinary)
        let keptProject = try Data(contentsOf: projects)
        precondition(keptChat == ordinaryBytes && keptProject == projectBytes)
        var tooLarge = actual
        tooLarge.details = String(repeating: "x", count: 24_001)
        do { try reopened.save(tooLarge); fatalError("Over-limit edit accepted") }
        catch BoltWorkDraftStore.Failure.invalidDraft {}
        let kept = try reopened.load()
        precondition(kept == actual)
        let link = folder.appendingPathComponent("LinkedWork", isDirectory: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: workPath)
        do { _ = try BoltWorkDraftStore(directory: link); fatalError("Symlink root accepted") }
        catch BoltWorkDraftStore.Failure.invalidStorage {}
        print("PASS Work draft round trip on restart, surrounding Chat/Projects untouched, bounds and symlink rejection")
    }
}
