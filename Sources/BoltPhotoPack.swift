import Foundation

struct BoltPhotoPack: Sendable {
    enum UNet: Sendable { case split, single }
    struct Rejection: LocalizedError {
        let issue: String
        var errorDescription: String? { issue }
    }
    let root: URL
    let unet: UNet

    static func bundled(inResourceDirectory resources: URL? = Bundle.main.resourceURL) -> Self? {
        guard let resources, resources.isFileURL else { return nil }
        let candidate = resources.appendingPathComponent("BoltImagePack", isDirectory: true)
        return try? inspect(candidate)
    }

    static func inspect(_ root: URL) throws -> Self {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        let rootInfo = try root.resourceValues(forKeys: keys)
        guard root.isFileURL, rootInfo.isDirectory == true, rootInfo.isSymbolicLink == false else {
            throw Rejection(issue: "Choose a local extracted Core ML model folder.")
        }
        func require(_ name: String, directory: Bool) throws {
            let child = root.appendingPathComponent(name, isDirectory: directory)
            guard let info = try? child.resourceValues(forKeys: keys),
                  info.isSymbolicLink == false else { throw Rejection(issue: "Missing or linked model resource: \(name).") }
            if directory {
                guard info.isDirectory == true, !(try fm.contentsOfDirectory(atPath: child.path)).isEmpty else {
                    throw Rejection(issue: "Model resource \(name) is not a populated folder.")
                }
            } else {
                guard info.isRegularFile == true, let size = info.fileSize, (1...16_000_000).contains(size) else {
                    throw Rejection(issue: "Tokenizer resource \(name) is not a valid local file.")
                }
            }
        }
        for folder in ["TextEncoder.mlmodelc", "VAEDecoder.mlmodelc", "SafetyChecker.mlmodelc"] {
            try require(folder, directory: true)
        }
        for name in ["vocab.json", "merges.txt"] { try require(name, directory: false) }
        func present(_ name: String) -> Bool {
            let url = root.appendingPathComponent(name)
            return fm.fileExists(atPath: url.path) || (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
        }
        let single = present("Unet.mlmodelc")
        let a = present("UnetChunk1.mlmodelc"), b = present("UnetChunk2.mlmodelc")
        if single && !a && !b {
            try require("Unet.mlmodelc", directory: true)
            return Self(root: root, unet: .single)
        }
        if !single && a && b {
            try require("UnetChunk1.mlmodelc", directory: true)
            try require("UnetChunk2.mlmodelc", directory: true)
            return Self(root: root, unet: .split)
        }
        throw Rejection(issue: "Keep either a complete split UNet or a single UNet in the model folder, not both.")
    }
}
