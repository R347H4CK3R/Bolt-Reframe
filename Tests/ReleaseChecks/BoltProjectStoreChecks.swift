import Foundation

@main struct BoltProjectStoreChecks {
    static func main() throws {
        let fm = FileManager.default
        let testRoot = fm.temporaryDirectory.appendingPathComponent("BoltProjectsTest-" + UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: testRoot) }
        try fm.createDirectory(at: testRoot, withIntermediateDirectories: true)
        let store = try BoltProjectStore(root: testRoot.appendingPathComponent("Projects", isDirectory: true))
        let sourceA = testRoot.appendingPathComponent("scope.txt")
        let sourceB = testRoot.appendingPathComponent("scope-copy.txt")
        let bytesA = Data("synthetic independently imported alpha".utf8)
        let bytesB = Data("synthetic independently imported beta".utf8)
        try bytesA.write(to: sourceA)
        try bytesB.write(to: sourceB)

        var alpha = try store.create(title: "Alpha")
        var beta = try store.create(title: "Beta")
        alpha.brief = "Independent draft alpha"
        alpha.notes = "Private notes alpha"
        alpha.tasks = [.init(title: "Mark alpha ready", isDone: true)]
        beta.brief = "Independent draft beta"
        beta.notes = "Private notes beta"
        beta.tasks = [.init(title: "Mark beta ready", isDone: false)]
        alpha = try store.attach(sourceA, to: alpha)
        beta = try store.attach(sourceB, to: beta)
        try fm.removeItem(at: sourceA)
        try fm.removeItem(at: sourceB)

        let relaunched = try BoltProjectStore(root: testRoot.appendingPathComponent("Projects", isDirectory: true))
        let titles = Set(try relaunched.list().map(\.title))
        precondition(titles == ["Alpha", "Beta"])
        let readA = try relaunched.read(alpha.id)
        let readB = try relaunched.read(beta.id)
        precondition(readA.brief == "Independent draft alpha" && readB.brief == "Independent draft beta")
        precondition(readA.notes != readB.notes && readA.tasks[0].isDone && !readB.tasks[0].isDone)
        let actualA = try Data(contentsOf: relaunched.fileURL(readA.attachments[0], in: readA.id))
        let actualB = try Data(contentsOf: relaunched.fileURL(readB.attachments[0], in: readB.id))
        precondition(actualA == bytesA && actualB == bytesB)
        do {
            _ = try relaunched.fileURL(readA.attachments[0], in: readB.id)
            fatalError("An Alpha attachment was exposed by Beta")
        } catch BoltProjectError.attachmentUnavailable {}

        let oversize = testRoot.appendingPathComponent("oversize.txt")
        try Data(repeating: 65, count: BoltProjectStore.maximumAttachmentBytes + 1).write(to: oversize)
        do {
            _ = try relaunched.attach(oversize, to: readA)
            fatalError("An over-limit attachment was accepted")
        } catch BoltProjectError.invalidAttachment {}

        let hidden = testRoot.appendingPathComponent("hidden.txt")
        try fm.createSymbolicLink(at: hidden, withDestinationURL: oversize)
        do {
            _ = try relaunched.attach(hidden, to: readA)
            fatalError("A symlink attachment was followed")
        } catch BoltProjectError.invalidAttachment {}

        var invalid = readB; invalid.title = ""
        do {
            try relaunched.save(invalid)
            fatalError("Invalid replacement destroyed the valid saved Project")
        } catch BoltProjectError.invalidProject {}
        let keptA = try relaunched.read(alpha.id)
        let keptB = try relaunched.read(beta.id)
        precondition(keptA.attachments.count == 1 && keptB.title == "Beta")
        print("PASS restarted independent drafts, notes, tasks and file bytes; cross-project lookup, oversize, symlink and invalid save rejected.")
    }
}
