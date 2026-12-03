import Foundation

@main struct BoltTemporaryWorkspaceStartupChecks {
    static func main() throws {
        let manager = FileManager.default
        let sandbox = manager.temporaryDirectory.appendingPathComponent("BoltNativeStartupQA-" + UUID().uuidString, isDirectory: true)
        defer { try? manager.removeItem(at: sandbox) }
        try manager.createDirectory(at: sandbox, withIntermediateDirectories: true)
        let orphan = BoltTemporaryWorkspace.newRoot(in: sandbox)
        let orphanDesk = orphan.appendingPathComponent("VirtualDesk", isDirectory: true)
        try manager.createDirectory(at: orphanDesk, withIntermediateDirectories: true)
        try Data("synthetic interrupted content".utf8).write(to: orphanDesk.appendingPathComponent("fixture.txt"))

        let ordinary = sandbox.appendingPathComponent("ImportedText", isDirectory: true)
        try manager.createDirectory(at: ordinary, withIntermediateDirectories: false)
        let ordinaryFile = ordinary.appendingPathComponent("ordinary.txt")
        let ordinaryBytes = Data("ordinary input survives cleanup".utf8)
        try ordinaryBytes.write(to: ordinaryFile)
        let similar = sandbox.appendingPathComponent("Bolt-Temporary-NotOwned", isDirectory: true)
        try manager.createDirectory(at: similar, withIntermediateDirectories: false)
        let link = BoltTemporaryWorkspace.newRoot(in: sandbox)
        try manager.createSymbolicLink(at: link, withDestinationURL: ordinary)

        BoltTemporaryWorkspace.discardInterruptedTurns(in: sandbox)
        precondition(!manager.fileExists(atPath: orphan.path))
        precondition(manager.fileExists(atPath: similar.path))
        precondition(manager.fileExists(atPath: link.path))
        let kept = try Data(contentsOf: ordinaryFile)
        precondition(kept == ordinaryBytes)
        print("PASS: removed interrupted temporary Desk; preserved ordinary files, lookalike folder and symlink.")
    }
}
