import Foundation

/// Handle only exact, user-written directives for bounded on-device transforms.
struct BoltQuickTool {
    let call: ToolCall
    static func parse(_ request: String) -> Self? {
        guard request.utf8.count <= 850, !request.utf8.contains(0),
              let split = request.firstIndex(of: ":") else { return nil }
        let title=request[..<split].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let body=request[request.index(after:split)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        func tool(_ name: String, _ args: [String:String]) -> Self { Self(call: ToolCall(tool:name,args:args)) }
        switch title {
        case "format json": return tool("format_json", ["document":body])
        case "minify json": return tool("minify_json", ["document":body])
        case "count words": return tool("text_stats", ["text":body])
        case "sort lines": return tool("sort_lines", ["text":body])
        case "calculate":
            let pattern = #"^([+-]?[0-9]{1,14}(?:\.[0-9]{1,14})?)\s*([+*/-])\s*([+-]?[0-9]{1,14}(?:\.[0-9]{1,14})?)$"#
            guard let m = try? NSRegularExpression(pattern: pattern).firstMatch(in: body, range: NSRange(body.startIndex..., in:body)),
                  let a = Range(m.range(at:1), in:body), let b = Range(m.range(at:2), in:body),
                  let c = Range(m.range(at:3), in:body),
                  let op = ["+":"add","-":"subtract","*":"multiply","/":"divide"][String(body[b])] else { return nil }
            return tool("calculate", ["left":String(body[a]),"operation":op,"right":String(body[c])])
        default: return nil
        }
    }

    static func usage(for tool: String) -> String? {
        switch tool {
        case "format_json": return "Format JSON: {\"name\":\"Bolt\"}"
        case "minify_json": return "Minify JSON: {\"name\": \"Bolt\"}"
        case "text_stats": return "Count words: your text here"
        case "sort_lines": return "Sort lines: paste one item per line"
        case "calculate": return "Calculate: 12.5 * 2"
        default: return nil
        }
    }
}
