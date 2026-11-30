import Foundation

func require(_ yes: @autoclosure () throws -> Bool, _ label: String) throws {
    if try !yes() { throw OneKitError.message("Failed: " + label) }
    print("PASS " + label)
}

@main
struct ToolCoreTests {
    static func main() throws {
        let top=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:top) }
        let root=top.appendingPathComponent("fixtures")
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        try Data("let device = \"pump\"\n".utf8).write(to:root.appendingPathComponent("main.swift"))
        try Data("blocked".utf8).write(to:root.appendingPathComponent("secret.txt"))
        try FileManager.default.createSymbolicLink(at:root.appendingPathComponent("outside.txt"),withDestinationURL:root.appendingPathComponent("secret.txt"))
        let t=ToolCore(folder:root)
        func run(_ name:String,_ args:[String:String]) throws -> String { try t.run(.init(tool:name,args:args)) }
        try require(run("list_files",[:])=="main.swift", "scoped listing")
        try require(run("read_text",["file":"main.swift"])=="let device = \"pump\"\n","read imported source")
        try require(run("search_text",["needle":"PUMP"]).contains("main.swift:1"),"case-insensitive search")
        try require(run("preview_diff",["file":"main.swift","replacement":"let device = \"valve\"\n"]).contains("+1:"),"diff preview")
        try require(t.text("main.swift").contains("pump"),"preview did not change input")
        try require(run("format_json",["document":"{\"x\":1}"]).contains("\n"),"format JSON")
        try require(run("summarize_csv",["document":"name,role\n\"A, B\",owner\n"])=="1 data rows; columns: name, role","quoted CSV")
        try require(run("calculate",["left":"0.1","right":"0.2","operation":"add"])=="0.3","exact decimal")
        try require(ToolCall.parse(#"{"tool":"list_files","args":{}}"#) != nil,"parse a structured call")
        try require(ToolCall.parse(#"{"tool":"list_files","args":{"n":4}}"#)==nil,"arguments must be strings")
        try require((try? run("read_text",["file":"../secret.txt"]))==nil,"path outside sandbox blocked")
        try require((try? run("read_text",["file":"outside.txt"]))==nil,"symlink blocked")
        try require((try? run("run_shell",["command":"not run"]))==nil,"unregistered tool blocked")
        let local = try ToolManifest.select(Data(contentsOf:URL(fileURLWithPath:"ModelPack/onekit-tools.json")))
        try require(local.tools.count == 35,"all 35 manifest tools validated")
        try require(local.prompt(for:"Use search_text").hasPrefix("search_text {needle}"),"explicit schema selected")
        try require(!local.prompt(for:"Use search_text").contains("base64_decode"),"unrelated schemas omitted")

        try require((try? ToolManifest.select(Data(#"{"version":1,"tools":[{"name":"run_shell","args":[]}]}"#.utf8)))==nil,"untrusted model tool rejected")
        try require(run("text_stats",["text":"one two\nthree"])=="3 words, 2 lines, 13 characters","text counts")
        try require(run("sort_lines",["text":"two\none"])=="one\ntwo","sort lines")
        try require(run("dedupe_lines",["text":"a\nb\na"])=="a\nb","deduplicate lines")
        try require(run("replace_text",["text":"a and a","find":"a","replacement":"b"]).contains("b bnd b"),"literal replacement preview")
        try require(run("base64_encode",["text":"hello"])=="aGVsbG8=","Base64 encoding")
        try require(run("base64_decode",["text":"aGVsbG8="])=="hello","Base64 decoding")
        try require(run("parse_url",["url":"https://example.org/a?q=b"]).contains("Host: example.org"),"offline URL inspection")
        try require(run("csv_to_json",["document":"a,b\n1,2"])==#"[{"a":"1","b":"2"}]"#,"CSV to JSON")
        try require(run("convert_units",["value":"2","from":"in","to":"mm"])=="50.8 mm","length conversion")
        try require(run("convert_units",["value":"32","from":"F","to":"C"])=="0 C","temperature conversion")
        try require((try? run("convert_units",["value":"2","from":"in","to":"kg"]))==nil,"incompatible units rejected")
        try require(run("add_days",["date":"2028-02-28","days":"1"])=="2028-02-29","calendar leap-day addition")
        try require((try? run("add_days",["date":"2027-02-29","days":"1"]))==nil,"invalid calendar date rejected")
        try require(run("date_difference",["start":"2026-12-31","end":"2027-01-03"])=="3 days","calendar date difference")
        try require(run("json_keys",["document":#"{"b":1,"a":true}"#])=="a\nb","JSON keys")
        try require(run("minify_json",["document":#"{ "x" : 1 }"#])==#"{"x":1}"#,"compact JSON")
        try require(run("markdown_headings",["text":"# A\nparagraph\n## B"])=="A\n  B","Markdown structure")
        try require(run("filter_lines",["text":"apple\nseed","needle":"SEED"])=="seed","line filtering")
        try require(run("extract_urls",["text":"Go to https://example.org/path."])=="https://example.org/path","extract links without visiting")
        try require(run("uri_encode",["text":"a b"])=="a%20b","percent encoding")
        try require(run("uri_decode",["text":"a%20b"])=="a b","percent decoding")
        try t.desk.saveFromUser("Pump memo","Use chalk.")
        try require(run("desk_list_notes",[:])=="Pump memo","desk listing")
        try require(run("desk_read_note",["name":"Pump memo"])=="Use chalk.","desk read")
        try require(run("desk_preview_note",["name":"Test","text":"Preview"]).contains("not saved"),"desk note preview")
        try require(t.desk.notes()==["Pump memo"],"desk preview does not save")
        try require(run("desk_run_program",["program":DeskCore.sample])=="96","desk guest CPU executes real integer stack instructions")
        try require((try? DeskCore.execute("HOST ls"))==nil,"desk cannot run host commands")
        try require(DeskCore.execute("let length = 12\nlet area = length * 8\nset area = area + 1\nprint area") == "97", "guest script variables and math")
        try require((try? DeskCore.execute("let x = 7\nprint x / 0")) == nil, "guest script division remains trapped")
        try require((try? DeskCore.execute("let x = 7\nsh -c ls")) == nil, "guest script never invokes system shell")

        try require((try? DeskCore.execute("PUSH 1\nPUSH 0\nDIV"))==nil,"guest division failure isolated")
        try require(run("line_numbers",["text":"x\ny"])=="1: x\n2: y","number lines")
        try require(run("normalize_whitespace",["text":"x  y\n z"])=="x y z","normalize whitespace")
        try require(run("json_get",["document":#"{"foo":42}"#,"key":"foo"])=="42","top-level JSON value")
        try require(run("csv_column",["document":"label,value\na,8", "column":"value"])=="8","CSV column")
        try require(run("seconds_hms",["seconds":"3661"])=="01:01:01","seconds to elapsed time")
        try require(run("create_slug",["text":"Café and Tools"])=="cafe-and-tools","create URL slug")
        let recipe=try DeskRecipe.opened(Data(#"{"version":1,"name":"Clean and count","steps":[{"tool":"normalize_whitespace","args":{"text":"one   two three"}},{"tool":"text_stats","args":{"text":"$previous"}}]}"#.utf8))
        try require(recipe.run(in:t).contains("3 words"),"recipe chains real bounded tools")
        try require((try? DeskRecipe.opened(Data(#"{"version":1,"name":"Bad","steps":[{"tool":"host_shell","args":{}}]}"#.utf8)))==nil,
                    "recipe cannot grant itself new host capabilities")
        try require(DeskRecipe.permittedDownload("https://raw.githubusercontent.com/repo/x/main/recipe.json").host=="raw.githubusercontent.com",
                    "allowed public recipe source")
        for blocked in ["http://raw.githubusercontent.com/repo/a","https://127.0.0.1/x",
                        "https://raw.githubusercontent.com@evil.test/x","https://raw.githubusercontent.com/repo/a?token=a"] {
            try require((try? DeskRecipe.permittedDownload(blocked))==nil,"blocked unsafe recipe URL")
        }



    }
}
