import Foundation
@main struct BoltQuickToolChecks {
    static func main() throws {
        func check(_ yes: Bool, _ why: String) { if !yes { print("FAIL: \(why)"); exit(1) } }
        let core=ToolCore(folder: URL(fileURLWithPath:"/no-files-needed-by-quick-tools"))
        let request = BoltQuickTool.parse("Calculate: 12.5 * 2")
        check(request?.call.tool == "calculate", "direct calculation")
        check(try core.run(request!.call) == "25", "real tool output")
        check(try core.run(BoltQuickTool.parse(" calculate: -6 / +2 ")!.call) == "-3", "signed division")
        let source = "{\"b\":2,\"a\":1}"
        let formatted = try core.run(BoltQuickTool.parse("Format JSON: \(source)")!.call)
        check(formatted.contains("\n") && formatted.contains("\"a\""), "real JSON formatter")
        check(BoltQuickTool.parse("Minify JSON: \(source)")?.call.args["document"] == source, "preserve payload")
        check(try core.run(BoltQuickTool.parse("Count words: one two")!.call).hasPrefix("2 words"), "real text stats")
        check(BoltQuickTool.parse("Sort lines: z\na")?.call.args["text"] == "z\na", "preserve multiline")
        for invalid in ["Can you calculate: 2+2", "Calculate: 1+2+3", "Calculate: 1e3+2", "Format JSON:", "Count words: "+String(repeating:"a",count:1000), "Run command: whoami", "Format JSON: "+String(UnicodeScalar(0))] {
            check(BoltQuickTool.parse(invalid)==nil, "reject \(invalid.prefix(30))")
        }
        print("PASS: actual local tools, bounded argument parsing, and no inferred tool invocation.")
    }
}
