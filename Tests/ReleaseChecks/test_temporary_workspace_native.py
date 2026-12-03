#!/usr/bin/env python3
"""Run Bolt's exact workspace selectors and native ToolCore/DeskCore on synthetic data.

Usage: python3 candidate/test_temporary_workspace_native.py /path/to/patched/Bolt-Reframe
No Xcode project or model download is needed, only Swift 6 and Foundation.
--emit-swift emits the generated harness instead of compiling it.
"""
import argparse
import re
import subprocess
import tempfile
from pathlib import Path


def harness(source: str) -> str:
    match = re.search(
        r"(?ms)^    private func temporaryWorkspaceRoot\(\).*?"
        r"(?=^    func prompt\()", source
    )
    if not match:
        raise ValueError("Workspace selector methods absent: apply the Temporary Quick Workspace patch")
    methods = match.group(0)
    return """import Foundation

// Only this simulated ordinary storage root is a substitute. The selectors below,
// the layout mapping and the tool implementations come from the assembled app.
private enum Storage {
    static let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("Bolt-native-ordinary-" + UUID().uuidString, isDirectory: true)

    static func workspace() throws -> URL {
        let directory = root.appendingPathComponent("ImportedText", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

private struct WorkspaceRoute {
    let temporarySession: Bool

""" + methods + """    func exercise(_ body: (URL) throws -> Void) throws {
        let disposable = temporaryWorkspaceRoot()
        defer { if let disposable { try? FileManager.default.removeItem(at: disposable) } }
        let workspace = try toolWorkspace(disposable: disposable)
        try body(workspace)
    }
}

private enum Failure: Error {
    case failed(String)
    case interrupted
}

private func verify(_ actual: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try actual() else { throw Failure.failed(message) }
}

@main struct TemporaryWorkspaceNative {
    static func main() throws {
        let manager = FileManager.default
        defer { try? manager.removeItem(at: Storage.root) }

        var quickRoot: URL?
        let temporary = WorkspaceRoute(temporarySession: true)
        try temporary.exercise { workspace in
            quickRoot = workspace.deletingLastPathComponent()
            let tool = ToolCore(folder: workspace)
            guard let quick = BoltQuickTool.parse("Calculate: 876 + 1") else {
                throw Failure.failed("quick fixture did not parse")
            }
            try verify(try tool.run(quick.call) == "877", "wrong quick tool result")
            try verify(!manager.fileExists(atPath: Storage.root.path), "temporary quick turn created ordinary storage")
        }
        guard let quickRoot else { throw Failure.failed("missing quick root") }
        try verify(!manager.fileExists(atPath: quickRoot.path), "completed quick turn left a directory")

        let regular = try Storage.workspace()
        let regularTools = ToolCore(folder: regular)
        try Data("ordinary-import".utf8).write(to: regular.appendingPathComponent("ordinary.txt"))
        try regularTools.desk.saveFromUser("Ordinary Note", "ordinary-note")

        var temporaryRoot: URL?
        do {
            try temporary.exercise { workspace in
                temporaryRoot = workspace.deletingLastPathComponent()
                let tools = ToolCore(folder: workspace)
                let list = ToolCall(tool: "list_files", args: [:])
                let notes = ToolCall(tool: "desk_list_notes", args: [:])
                try verify(try tools.run(list).isEmpty, "regular import leaked into temporary turn")
                try verify(try tools.run(notes).isEmpty, "regular desk note leaked into temporary turn")
                try verify(tools.desk.folder.deletingLastPathComponent() == temporaryRoot, "desk escaped the temporary root")
                try tools.desk.saveFromUser("Temporary Fixture", "only-in-this-turn")
                try verify(try tools.desk.read("Temporary Fixture") == "only-in-this-turn", "could not read temporary fixture")
                throw Failure.interrupted
            }
            throw Failure.failed("missing fixture interruption")
        } catch Failure.interrupted {}
        guard let temporaryRoot else { throw Failure.failed("missing temporary root") }
        try verify(quickRoot != temporaryRoot, "temporary turn reused a prior root")
        try verify(!manager.fileExists(atPath: temporaryRoot.path), "interrupted turn left its scratch or desk directory")
        try WorkspaceRoute(temporarySession: false).exercise { workspace in
            try verify(workspace == regular, "ordinary turn changed storage root")
            let tools = ToolCore(folder: workspace)
            try verify(try tools.text("ordinary.txt") == "ordinary-import", "regular file changed")
            try verify(try tools.desk.notes() == ["Ordinary Note"], "regular desk note set changed")
            try verify(try tools.desk.read("Ordinary Note") == "ordinary-note", "regular desk note changed")
        }
        print("PASS native quick tools, separate ImportedText/VirtualDesk, cleanup on success and throw, and preserved ordinary data")
    }
}
"""


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("root", nargs="?", type=Path, default=Path.cwd())
    cli.add_argument("--emit-swift", action="store_true")
    cli.add_argument("--source-stdin", action="store_true", help="Use stdin for OneKitApp.swift (emit only)")
    args = cli.parse_args()
    if args.source_stdin and not args.emit_swift:
        cli.error("--source-stdin requires --emit-swift")
    if args.source_stdin:
        import sys
        source = sys.stdin.read()
    else:
        source = (args.root / "Sources/OneKitApp.swift").read_text()
    generated = harness(source)
    if args.emit_swift:
        print(generated, end="")
    else:
        names = ["ToolCore.swift", "DeskCore.swift", "ToolManifest.swift", "UtilityCore.swift", "BoltQuickTool.swift", "BoltTemporaryWorkspace.swift"]
        with tempfile.TemporaryDirectory(prefix="bolt-workspace-native-") as folder:
            scratch = Path(folder)
            fixture = scratch / "TemporaryWorkspaceNative.swift"
            fixture.write_text(generated)
            binary = scratch / "workspace-native"
            files = [str(args.root / "Sources" / name) for name in names]
            subprocess.run(["swiftc", "-swift-version", "6", "-parse-as-library", *files, str(fixture), "-o", str(binary)], check=True)
            subprocess.run([str(binary)], check=True)
