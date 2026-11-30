import Foundation

@main struct StudioPhotoPackChecks {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        func folder(_ name: String) throws {
            let path = root.appendingPathComponent(name)
            try fm.createDirectory(at: path, withIntermediateDirectories: false)
            try Data([0]).write(to: path.appendingPathComponent("stub"))
        }
        func rejects() throws {
            do { _ = try BoltPhotoPack.inspect(root); fatalError("Invalid pack accepted") }
            catch is BoltPhotoPack.Rejection {}
        }
        try rejects()
        for name in ["TextEncoder.mlmodelc", "VAEDecoder.mlmodelc", "SafetyChecker.mlmodelc", "UnetChunk1.mlmodelc"] { try folder(name) }
        for name in ["vocab.json", "merges.txt"] { try Data("test".utf8).write(to: root.appendingPathComponent(name)) }
        try rejects()
        let chunk = root.appendingPathComponent("UnetChunk2.mlmodelc")
        try fm.createSymbolicLink(at: chunk, withDestinationURL: root.appendingPathComponent("UnetChunk1.mlmodelc"))
        try rejects()
        try fm.removeItem(at: chunk)
        try folder("UnetChunk2.mlmodelc")
        let allowed = try BoltPhotoPack.inspect(root)
        precondition(allowed.unet == .split)
        try folder("Unet.mlmodelc")
        try rejects()
        print("PASS photo pack folder preflight, missing weights, symlink and ambiguous UNet choices")
    }
}
