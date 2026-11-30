import Foundation

@main enum DeskURLTerminalChecks {
    static func main() throws {
        let note = "One: https://example.com/path?q=test\n[readme](https://raw.githubusercontent.com/example/repo/main/readme.md).\nAgain https://example.com/path?q=test\nfile:///private/file https://a.test@b.test/ javascript:alert(1)"
        let list = try DeskURLTerminal.run("urls", note: note)
        precondition(list == .text("1. https://example.com/path?q=test\n2. https://raw.githubusercontent.com/example/repo/main/readme.md"))
        precondition(tryValue("use 2", note) == .select("https://raw.githubusercontent.com/example/repo/main/readme.md"))
        precondition(tryValue("inspect 1", note) == .text("Scheme: https\nHost: example.com\nPath: /path"))
        precondition(tryValue("read 2", note) == .read("https://raw.githubusercontent.com/example/repo/main/readme.md"))
        precondition(tryValue("recipe 2", note) == .recipe("https://raw.githubusercontent.com/example/repo/main/readme.md"))
        for command in ["recipe 1", "read 1", "use -1", "use 0", "use 3", "use 1; rm -r", "read https://example.com", "curl https://example.com", "read 2 extra"] {
            do { _ = try DeskURLTerminal.run(command, note: note); fatalError("Unexpected success: \(command)") }
            catch is DeskURLTerminal.Error { }
        }
        for url in ["http://raw.githubusercontent.com/example/repo/main/a", "https://raw.githubusercontent.com:443/example/repo/main/a", "https://raw.githubusercontent.com/a?secret=x", "https://127.0.0.1/a", "https://raw.githubusercontent.com@evil.test/a"] {
            precondition(DeskURLTerminal.publicTextURL(url) == nil)
        }
        precondition(tryValue(#"tool {"tool":"calculate","args":{"left":"2","right":"9","operation":"add"}}"#, note)
            == .tool(#"{"tool":"calculate","args":{"left":"2","right":"9","operation":"add"}}"#))
        let args = try DeskURLTerminal.bind(["url":"$url","text":"prefix $url"], selectedURL:"https://example.com/?q=a")
        precondition(args["url"] == "https://example.com/?q=a" && args["text"] == "prefix $url")
        do { _ = try DeskURLTerminal.bind(["url":"$url"], selectedURL:nil); fatalError("Unselected URL") }
        catch is DeskURLTerminal.Error { }
        precondition(tryValue(#"plan {"version":1,"name":"test","steps":[]}"#, note)
            == .plan(#"{"version":1,"name":"test","steps":[]}"#))
        if case .tool(let request) = try DeskURLTerminal.run(#"tool {"tool":"parse_url","args":{"url":"$url"}}"#, note: note),
           let call = ToolCall.parse(request) {
            let bound = ToolCall(tool: call.tool,
                                args: try DeskURLTerminal.bind(call.args, selectedURL: "https://example.com/path"))
            let core = ToolCore(folder: FileManager.default.temporaryDirectory)
            let output = try core.run(bound)
            precondition(output.contains("example.com") && output.contains("/path"))
        } else { fatalError("URL did not reach the installed tool") }
        precondition(tryValue("ask summarize files", note) == .ask("summarize files"))
        precondition(tryValue("research water towers", note) == .research("water towers"))
        let reviewed = try DeskRecipe.opened(Data(#"{"version":1,"name":"Sum","steps":[{"tool":"calculate","args":{"left":"2","right":"9","operation":"add"}}]}"#.utf8))
        let result = try reviewed.run(in: ToolCore(folder: FileManager.default.temporaryDirectory))
        precondition(result.contains("calculate") && result.contains("11"))
        let executable = Data(#"{"version":1,"name":"Run command","steps":[{"tool":"shell","args":{"command":"echo nope"}}]}"#.utf8)
        do { _ = try DeskRecipe.opened(executable); fatalError("Accepted unregistered executable") }
        catch is OneKitError { }
        print("URL terminal: list, inspect, select, explicit read and rejection checks passed")
    }

    private static func tryValue(_ input: String, _ note: String) -> DeskURLTerminal.Output {
        try! DeskURLTerminal.run(input, note: note)
    }
}
