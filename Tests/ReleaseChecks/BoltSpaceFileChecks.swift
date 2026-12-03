import Foundation
@main struct BoltSpaceFileChecks {
    static func main() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("BoltSpaceFixture-"+UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let folder = base.appendingPathComponent("library")
        let source = base.appendingPathComponent("Data.csv")
        let exact = Data("type,price\nA,13\n".utf8)
        try exact.write(to: source)
        let store = BoltSpaceFileStore(folder: folder, fileLimit: 64, totalLimit: 68)
        let first = try store.importFile(source)
        precondition(first.kind == .sheets && first.name == "Data.csv")
        try FileManager.default.removeItem(at: source)
        let reopened = try BoltSpaceFileStore(folder: folder, fileLimit: 64, totalLimit: 68).records()
        precondition(reopened == [first])
        let got = try Data(contentsOf: store.localURL(first))
        precondition(got == exact)
        func expectRejected(_ name: String, _ data: Data) throws {
            let item = base.appendingPathComponent(name)
            try data.write(to: item)
            do { _ = try store.importFile(item); fatalError("Unexpected import: " + name) }
            catch is BoltSpaceFileError { }
        }
        try expectRejected("active.html", Data("<script></script>".utf8))
        try expectRejected("tooBig.pdf", Data(repeating: 0, count: 65))
        try expectRejected("renamed.pdf", Data("not a pdf".utf8))
        try expectRejected("overBudget.csv", Data(repeating: 65, count: 60))
        let fakeLink = base.appendingPathComponent("link.csv")
        try FileManager.default.createSymbolicLink(at: fakeLink, withDestinationURL: try store.localURL(first))
        do { _ = try store.importFile(fakeLink); fatalError("Symlink accepted") }
        catch is BoltSpaceFileError { }
        let finalRecords = try store.records(); precondition(finalRecords == [first])
        let claims = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        precondition(!claims.contains { $0.hasPrefix(".incoming-") })
        precondition(BoltSpaceFileKind.forName("Page.md") == .text)
        precondition(BoltSpaceFileKind.forName("photo.PNG") == .images)
        precondition(BoltSpaceFileKind.forName("Source.webloc") == .sites)
        precondition(BoltSpaceFileKind.forName("export.pdf") == .pdf)
        let linkFolder = base.appendingPathComponent("bookmarks")
        let linkStore = BoltSpaceFileStore(folder: linkFolder)
        let web = base.appendingPathComponent("Reference.webloc")
        let address = "https://example.com/reference"
        try PropertyListSerialization.data(fromPropertyList: ["URL": address], format: .xml, options: 0).write(to: web)
        let bookmark = try linkStore.importFile(web)
        let readback = try BoltSpaceFileStore.bookmarkText(at: linkStore.localURL(bookmark))
        precondition(readback == address && bookmark.kind == .sites)
        try PropertyListSerialization.data(fromPropertyList: ["URL": "file:///etc/passwd"], format: .xml, options: 0).write(to: web)
        do { _ = try linkStore.importFile(web); fatalError("file scheme accepted") }
        catch is BoltSpaceFileError { }
        try linkStore.remove(bookmark)
        let left = try linkStore.records(); precondition(left.isEmpty)
        precondition(FileManager.default.fileExists(atPath: web.path), "Remove must never touch the original")
        print("PASS exact local file copy and reopening, safe type filter, symlinks, bad PDF, file/total limits, atomic cleanup")
    }
}
