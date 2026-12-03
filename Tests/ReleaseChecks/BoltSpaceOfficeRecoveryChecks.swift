import Foundation
import Dispatch

@main struct BoltSpaceOfficeRecoveryChecks {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("SpaceRecoveryQA-" + UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let folder = root.appendingPathComponent("library", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("new.txt")
        let manual = Data("synthetic existing committed copy".utf8)
        let committed = folder.appendingPathComponent(UUID().uuidString + "--kept.txt")
        let abandoned = folder.appendingPathComponent(".incoming-" + UUID().uuidString)
        let lookalike = folder.appendingPathComponent(".incoming-" + UUID().uuidString + ".txt")
        let lower = folder.appendingPathComponent(".incoming-a1234567-bcd1-4720-bef4-1234567890ab")
        let linked = folder.appendingPathComponent(".incoming-" + UUID().uuidString)
        let dangling = folder.appendingPathComponent(".incoming-" + UUID().uuidString)
        let hiddenDirectory = folder.appendingPathComponent(".incoming-" + UUID().uuidString, isDirectory: true)
        try manual.write(to: committed)
        try Data("orphaned stream bytes".utf8).write(to: abandoned)
        try Data("not a stage".utf8).write(to: lookalike)
        try Data("not canonical".utf8).write(to: lower)
        try fm.createSymbolicLink(at: linked, withDestinationURL: committed)
        try fm.createSymbolicLink(at: dangling, withDestinationURL: root.appendingPathComponent("missing-fixture"))
        try fm.createDirectory(at: hiddenDirectory, withIntermediateDirectories: false)
        try Data("new committed bytes".utf8).write(to: source)

        let store = BoltSpaceFileStore(folder: folder)
        let initial = try store.records()
        precondition(initial.count == 1)
        let copied = try store.importFile(source)
        precondition(!fm.fileExists(atPath: abandoned.path), "Canonical abandoned file was not recovered")
        precondition(fm.fileExists(atPath: lookalike.path) && fm.fileExists(atPath: lower.path))
        precondition(fm.fileExists(atPath: linked.path) && fm.fileExists(atPath: hiddenDirectory.path))
        let danglingTarget = try fm.destinationOfSymbolicLink(atPath: dangling.path)
        precondition(danglingTarget.hasSuffix("/missing-fixture"))
        let saved = try Data(contentsOf: committed)
        precondition(saved == manual)
        let retained = try store.records()
        precondition(retained.count == 2)
        let own = try store.localURL(copied)
        precondition(fm.fileExists(atPath: own.path))
        let afterFirstImport = folder.appendingPathComponent(".incoming-" + UUID().uuidString)
        try Data("mimics a new process-active stage".utf8).write(to: afterFirstImport)
        _ = try store.importFile(source)
        precondition(fm.fileExists(atPath: afterFirstImport.path), "Recovery ran a second time during the same process")

        let quota = root.appendingPathComponent("quota", isDirectory: true)
        let constrained = BoltSpaceFileStore(folder: quota, fileLimit: 64, totalLimit: 22, itemLimit: 1)
        DispatchQueue.concurrentPerform(iterations: 8) { _ in _ = try? constrained.importFile(source) }
        let admitted = try constrained.records()
        precondition(admitted.count == 1, "Racing imports bypassed the one-item quota")
        try constrained.remove(admitted[0])
        let later = try constrained.records()
        precondition(later.isEmpty)
        for ext in ["docx", "pptx", "xlsx", "pages", "numbers", "key"] {
            precondition(BoltSpaceFileKind.forName("Fixture." + ext)?.isOfficeDocument == true)
        }
        for ext in ["docm", "xlsm", "pptm", "exe", "html", "zip"] {
            precondition(BoltSpaceFileKind.forName("Fixture." + ext) == nil)
        }
        let renamedText = root.appendingPathComponent("not-office.docx")
        try manual.write(to: renamedText)
        do {
            _ = try store.importFile(renamedText)
            fatalError("Plain text with a DOCX suffix was accepted")
        } catch BoltSpaceFileError.invalidOffice {}
        let iWorkFolder = root.appendingPathComponent("Package.pages", isDirectory: true)
        try fm.createDirectory(at: iWorkFolder, withIntermediateDirectories: false)
        do {
            _ = try store.importFile(iWorkFolder)
            fatalError("An iWork package directory was copied as a regular file")
        } catch BoltSpaceFileError.unsafe {}
        if CommandLine.arguments.count == 2 {
            let doc = URL(fileURLWithPath: CommandLine.arguments[1])
            let loaded = try store.importFile(doc)
            let sourceBytes = try Data(contentsOf: doc)
            let retainedBytes = try Data(contentsOf: store.localURL(loaded))
            precondition(loaded.kind == .officeDocument && retainedBytes == sourceBytes)
        }
        print("PASS before-first-import recovery, strict preservation, quota race, Office allowlist and byte-identical fixture copy")
    }
}
