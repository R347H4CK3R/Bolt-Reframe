import Foundation
import CryptoKit

enum Storage {
    static let packedModelFileName = "BoltCore.gguf"
    private static let modelLimit = 2_700_000_000

    static func home() throws -> URL {
        let folder = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            .appendingPathComponent("Bolt",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        return folder
    }

    static func workspace() throws -> URL {
        let dir = try home().appendingPathComponent("ImportedText",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        return dir
    }

    static func currentModel() throws -> URL {
        try home().appendingPathComponent("OfflineModel.gguf")
    }

    static func activeModel() throws -> URL? {
        let imported=try currentModel()
        if FileManager.default.fileExists(atPath:imported.path) { return imported }
        return Bundle.main.url(forResource:"BoltCore",withExtension:"gguf")
            ?? Bundle.main.url(forResource:"BundledModel",withExtension:"gguf")
    }

    static func desk() throws -> DeskCore {
        let dir=try home().appendingPathComponent("VirtualDesk",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        return DeskCore(folder:dir)
    }

    static func recoverInterruptedModelImports() {
        BoltModelImportGate.exclusive {
            guard let support = try? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false
            ) else { return }
            let root = support.appendingPathComponent("Bolt", isDirectory: true)
            guard let kind = try? root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  kind.isDirectory == true, kind.isSymbolicLink == false else { return }
            BoltModelImportGate.discardInterruptedStages(in: root)
        }
    }

    static func importModel(_ provided: URL) throws {
        try BoltModelImportGate.exclusive {
            try importModelExclusively(provided)
        }
    }

    private static func importModelExclusively(_ provided: URL) throws {
        let access = provided.startAccessingSecurityScopedResource()
        defer { if access { provided.stopAccessingSecurityScopedResource() } }
        guard provided.pathExtension.lowercased()=="gguf" else { throw OneKitError.message("Choose a .gguf file.") }
        let values = try provided.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let bytes = values.fileSize,
              bytes >= 1024*1024, bytes <= modelLimit else {
            throw OneKitError.message("Choose a single regular GGUF file under 2.7 GB.")
        }
        let h = try FileHandle(forReadingFrom:provided)
        defer { try? h.close() }
        let prefix = [UInt8](try h.read(upToCount:8) ?? Data())
        guard prefix.count == 8, prefix.prefix(4).elementsEqual([71,71,85,70]),
              [UInt8(2),UInt8(3)].contains(prefix[4]), prefix.suffix(3).allSatisfy({$0==0}) else {
            throw OneKitError.message("This isn’t a supported GGUF v2/v3 file.")
        }
        let target = try currentModel()
        let scratch = target.deletingLastPathComponent().appendingPathComponent(".import-\(UUID().uuidString).gguf")
        defer { try? FileManager.default.removeItem(at:scratch) }
        guard let planURL=Bundle.main.url(forResource:"packing-plan",withExtension:"json"),
              let manifestURL=Bundle.main.url(forResource:"onekit-tools",withExtension:"json") else {
            throw OneKitError.message("The app's model tool resources are missing.")
        }
        let plan=try JSONDecoder().decode(ModelHeaderPlan.self,from:Data(contentsOf:planURL))
        var expected = bytes
        if bytes==plan.oldBytes || bytes==plan.newBytes {
            try h.seek(toOffset:0)
            let needsPacking=bytes==plan.oldBytes
            let manifest=try Data(contentsOf:manifestURL)
            expected=plan.newBytes
            guard FileManager.default.createFile(atPath:scratch.path,contents:nil) else {
                throw OneKitError.message("Could not create the local file. Check available storage.")
            }
            let out=try FileHandle(forWritingTo:scratch)
            defer { try? out.close() }
            var sourceHash=SHA256()
            var outputHash=SHA256()
            if needsPacking {
                let original=try h.read(upToCount:plan.dataStart) ?? Data()
                let patched=try plan.rewrite(original,manifest:manifest)
                sourceHash.update(data:original)
                outputHash.update(data:patched)
                try out.write(contentsOf:patched)
            }
            while let block=try h.read(upToCount:4*1024*1024),!block.isEmpty {
                sourceHash.update(data:block)
                outputHash.update(data:block)
                try out.write(contentsOf:block)
            }
            // Only the exact published download and exact packed derivative may take this path.
            let fingerprint={ (digest:SHA256.Digest) in digest.map { String(format:"%02x",$0) }.joined() }
            guard fingerprint(sourceHash.finalize())==(needsPacking ? plan.oldSHA : plan.newSHA),
                  fingerprint(outputHash.finalize())==plan.newSHA else {
                throw OneKitError.message("File identity check failed. Re-download the official OneKit model source.")
            }
            try out.synchronize()
        } else {
            try FileManager.default.copyItem(at:provided,to:scratch)
        }
        let copied = try scratch.resourceValues(forKeys:[.fileSizeKey]).fileSize
        guard copied == expected else { throw OneKitError.message("The model copy was incomplete.") }
        if FileManager.default.fileExists(atPath:target.path) {
            _ = try FileManager.default.replaceItemAt(target,withItemAt:scratch,backupItemName:nil,options:[])
        } else { try FileManager.default.moveItem(at:scratch,to:target) }
        var safe = target
        var options = URLResourceValues();options.isExcludedFromBackup = true
        try? safe.setResourceValues(options)
    }

    static func importText(_ urls: [URL]) throws -> Int {
        let folder = try workspace()
        let core = ToolCore(folder:folder)
        var saved = 0
        for url in urls.prefix(ToolCore.maxFiles) {
            guard ToolCore.acceptable(url) else { continue }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let v = try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
                  v.isRegularFile == true, v.isSymbolicLink != true,
                  let bytes = v.fileSize,bytes <= ToolCore.maxFile else { continue }
            let target = folder.appendingPathComponent(url.lastPathComponent)
            guard !FileManager.default.fileExists(atPath:target.path),try core.files().count < ToolCore.maxFiles else { continue }
            let fh = try FileHandle(forReadingFrom:url)
            defer { try? fh.close() }
            let data = try fh.read(upToCount:ToolCore.maxFile+1) ?? Data()
            guard data.count <= ToolCore.maxFile, !data.contains(0),String(data:data,encoding:.utf8) != nil else { continue }
            try data.write(to:target,options:[.withoutOverwriting])
            saved += 1
        }
        return saved
    }

    static func loadSample() throws {
        let path = try workspace().appendingPathComponent("pump-room-demo.txt")
        if !FileManager.default.fileExists(atPath:path.path) {
            try Data("Valve label: east service inlet.\nCheck fixture after valve placement.\n".utf8)
                .write(to:path,options:[.withoutOverwriting])
        }
    }
}
