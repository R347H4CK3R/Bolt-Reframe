import Foundation

struct ToolManifest: Decodable, Sendable {
    struct Entry: Decodable, Equatable, Sendable {
        var name: String
        var args: [String]
    }
    let version: Int
    let tools: [Entry]

    static let expected: [Entry] = [
        .init(name:"list_files",args:[]), .init(name:"read_text",args:["file"]),
        .init(name:"search_text",args:["needle"]), .init(name:"preview_diff",args:["file","replacement"]),
        .init(name:"format_json",args:["document"]), .init(name:"summarize_csv",args:["document"]),
        .init(name:"calculate",args:["left","right","operation"]), .init(name:"text_stats",args:["text"]),
        .init(name:"sort_lines",args:["text"]), .init(name:"dedupe_lines",args:["text"]),
        .init(name:"replace_text",args:["text","find","replacement"]), .init(name:"base64_encode",args:["text"]),
        .init(name:"base64_decode",args:["text"]), .init(name:"parse_url",args:["url"]),
        .init(name:"csv_to_json",args:["document"])
    ] + UtilityCore.entries + DeskCore.entries

    static func select(_ raw: Data?) throws -> ToolManifest {
        guard let raw else { return Self(version:1,tools:expected) }
        guard raw.count <= 4096, let value=try? JSONDecoder().decode(Self.self,from:raw),
              value.version == 1, value.tools == expected else {
            throw OneKitError.message("This model’s tool list does not match the tools installed in OneKit.")
        }
        return value
    }

    func grammarForExplicitCall(_ request:String) -> String? {
        let q=request.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        guard let tool=tools.first(where:{ q.hasPrefix("call the "+$0.name+" tool ") || q.hasPrefix("use "+$0.name+" to ") }) else {return nil}
        // Names and fixed argument keys have already passed equality against the installed allowlist.
        func g(_ terminal:String) -> String {
            let rendered=(try? JSONEncoder().encode(terminal)) ?? Data()
            return String(decoding:rendered,as:UTF8.self)
        }
        var tokens=[g("{"),"ws",g("\"tool\""),"ws",g(":"),"ws",g("\""+tool.name+"\""),
                    "ws",g(","),"ws",g("\"args\""),"ws",g(":"),"ws",g("{"),"ws"]
        for (index, arg) in tool.args.enumerated() {
            if index>0 { tokens += [g(","),"ws"] }
            tokens += [g("\""+arg+"\""),"ws",g(":"),"ws","string","ws"]
        }
        tokens += [g("}"),"ws",g("}")]
        return "root ::= " + tokens.joined(separator:" ") + "\n" + #"""
        ws ::= [ \t\n\r]*
        string ::= "\"" char* "\""
        char ::= [^"\\\x00-\x1f] | "\\" (["\\/bfnrt] | "u" [0-9a-fA-F] [0-9a-fA-F] [0-9a-fA-F] [0-9a-fA-F])
        """#
    }

    func prompt(for request:String) -> String {
        let q=request.lowercased()
        let explicit=tools.filter { q.contains($0.name) }
        let bands: [([String],[String])] = [
            (["file","project","folder"],["list_files","read_text","search_text","preview_diff"]),
            (["csv","spreadsheet","table"],["summarize_csv","csv_to_json"]),
            (["json","format"],["format_json","json_keys","minify_json"]),
            (["calculate","math","multiply","divide","decimal"],["calculate"]),
            (["convert","measure","temperature","unit","gallon"],["convert_units"]),
            (["date","days","calendar","leap"],["add_days","date_difference"]),
            (["word","count","sort","duplicate","replace","filter","markdown"],["text_stats","sort_lines","dedupe_lines","replace_text","filter_lines","markdown_headings"]),
            (["desk","note","virtual computer","stack"],["desk_list_notes","desk_read_note","desk_preview_note","desk_run_program"]),
            (["slug","column","number lines","whitespace","seconds"],["line_numbers","normalize_whitespace","csv_column","json_get","seconds_hms","create_slug"]),
            (["url","link","encode","decode","base64"],["parse_url","extract_urls","uri_encode","uri_decode","base64_encode","base64_decode"])
        ]
        let names=Set(bands.filter{ row in row.0.contains(where:q.contains) }.flatMap { $0.1 })
        let narrow=tools.filter { names.contains($0.name) }
        // One model still selects the tool. A small schema menu avoids crowding the 2,048-token window.
        let menu = !explicit.isEmpty ? explicit : !narrow.isEmpty && narrow.count<=10 ? narrow : tools
        let rows = menu.map { $0.name + " {" + $0.args.joined(separator:",") + "}" }
        return rows.joined(separator:" | ") + "\nAll tool args are strings. calculate operation: add, subtract, multiply, divide. Use imported filenames. replace_text is a preview; parse_url does not open a site."
    }
}
