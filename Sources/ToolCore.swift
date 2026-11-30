import Foundation

enum OneKitError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case let .message(text) = self { return text }
        return nil
    }
}

struct ToolCall: Decodable, Equatable, Sendable {
    let tool: String
    let args: [String: String]
    static func parse(_ text: String) -> Self? {
        var source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if source.hasPrefix("```json\n"), source.hasSuffix("\n```") {
            source = String(source.dropFirst(8).dropLast(4))
        }
        guard source.hasPrefix("{"), source.utf8.count <= 11_000 else { return nil }
        return try? JSONDecoder().decode(Self.self, from: Data(source.utf8))
    }
}

struct ToolCore: Sendable {
    static let extensions: Set<String> = ["txt","md","py","swift","js","ts","html","css","json","csv","yaml","yml","toml","go","rs","c","h","cpp","sql"]
    static let maxFile = 96_000
    static let maxFiles = 50
    let folder: URL
    var desk: DeskCore { DeskCore(folder:folder.deletingLastPathComponent().appendingPathComponent("VirtualDesk",isDirectory:true)) }

    static func acceptable(_ url: URL) -> Bool {
        let n = url.lastPathComponent
        let lower = n.lowercased()
        return !n.hasPrefix(".") && n.count <= 120 && extensions.contains(url.pathExtension.lowercased())
            && !n.contains("/") && !n.contains("\\")
            && !["credential","password","secret","token","apikey","api_key"].contains(where:lower.contains)
    }

    func files() throws -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                           options: [.skipsHiddenFiles])
            .filter {
                guard Self.acceptable($0), let v = try? $0.resourceValues(forKeys:Set(keys)),
                      v.isRegularFile == true, v.isSymbolicLink != true,
                      let size = v.fileSize, size <= Self.maxFile else { return false }
                return true
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .prefix(Self.maxFiles).map { $0 }
    }

    func text(_ name: String) throws -> String {
        guard let file = try files().first(where: { $0.lastPathComponent == name }) else {
            throw OneKitError.message("File is not in the selected import folder.")
        }
        let reader = try FileHandle(forReadingFrom:file)
        defer { try? reader.close() }
        let d = try reader.read(upToCount:Self.maxFile + 1) ?? Data()
        guard d.count <= Self.maxFile, !d.contains(0), let s = String(data:d,encoding:.utf8) else {
            throw OneKitError.message("File is too large or not UTF-8 text.")
        }
        return s
    }

    func run(_ call: ToolCall) throws -> String {
        let a = call.args
        guard a.values.allSatisfy({ $0.utf8.count <= 8_000 }) else {
            throw OneKitError.message("Tool input is too long.")
        }
        func require(_ names: String...) throws {
            guard Set(a.keys) == Set(names) else { throw OneKitError.message("Unexpected or missing arguments.") }
        }
        switch call.tool {
        case "list_files":
            try require()
            return try files().map(\.lastPathComponent).joined(separator:"\n")
        case "read_text":
            try require("file")
            return String(try text(a["file"]!).prefix(2500))
        case "search_text":
            try require("needle")
            let needle = a["needle"]!
            guard !needle.isEmpty, needle.count <= 120 else { throw OneKitError.message("Enter a short search term.") }
            var hits: [String] = []
            for file in try files() {
                guard let content = try? text(file.lastPathComponent) else { continue }
                for (i,line) in content.components(separatedBy:"\n").enumerated()
                where line.localizedCaseInsensitiveContains(needle) {
                    hits.append("\(file.lastPathComponent):\(i+1): \(line.prefix(140))")
                    if hits.count >= 24 { return hits.joined(separator:"\n") + "\n[truncated]" }
                }
            }
            return hits.isEmpty ? "No matches." : hits.joined(separator:"\n")
        case "preview_diff":
            try require("file","replacement")
            let old = try text(a["file"]!).components(separatedBy:"\n")
            let new = a["replacement"]!.components(separatedBy:"\n")
            guard old.count <= 300, new.count <= 300 else { throw OneKitError.message("Preview supports up to 300 lines per version.") }
            let edits = new.difference(from:old)
            let display = edits.map { edit -> String in
                switch edit {
                case let .insert(offset, line, _): return "+\(offset+1): \(line)"
                case let .remove(offset, line, _): return "-\(offset+1): \(line)"
                }
            }
            return display.isEmpty ? "No changes." : display.joined(separator:"\n")
        case "format_json":
            try require("document")
            let input = Data(a["document"]!.utf8)
            let value = try JSONSerialization.jsonObject(with:input, options:[.fragmentsAllowed])
            let pretty = try JSONSerialization.data(withJSONObject:value, options:[.fragmentsAllowed,.prettyPrinted,.sortedKeys])
            return String(decoding:pretty,as:UTF8.self)
        case "summarize_csv":
            try require("document")
            let rows = try Self.csv(a["document"]!)
            guard let columns = rows.first, !columns.isEmpty, columns.count <= 60,
                  rows.allSatisfy({$0.count == columns.count}) else { throw OneKitError.message("CSV header or row width is invalid.") }
            return "\(rows.count-1) data rows; columns: " + columns.joined(separator:", ")
        case "calculate":
            try require("left","right","operation")
            let locale = Locale(identifier:"en_US_POSIX")
            func number(_ s: String) throws -> Decimal {
                guard s.range(of:#"^[+-]?[0-9]{1,14}(\.[0-9]{1,14})?$"#,options:.regularExpression) != nil,
                      let x = Decimal(string:s,locale:locale) else { throw OneKitError.message("Use plain decimal numbers.") }
                return x
            }
            var x = try number(a["left"]!), y = try number(a["right"]!), r = Decimal()
            let status: Decimal.CalculationError
            switch a["operation"]! {
            case "add": status = NSDecimalAdd(&r,&x,&y,.plain)
            case "subtract": status = NSDecimalSubtract(&r,&x,&y,.plain)
            case "multiply": status = NSDecimalMultiply(&r,&x,&y,.plain)
            case "divide": status = NSDecimalDivide(&r,&x,&y,.plain)
            default: throw OneKitError.message("Unknown arithmetic operation.")
            }
            guard status == .noError || status == .lossOfPrecision else { throw OneKitError.message("Could not compute this arithmetic operation.") }
            return NSDecimalNumber(decimal:r).stringValue + (status == .lossOfPrecision ? " (rounded)" : "")
        case "text_stats":
            try require("text")
            let t = a["text"]!
            let words = t.split(whereSeparator: \.isWhitespace).count
            let lines = t.isEmpty ? 0 : t.components(separatedBy:"\n").count
            return "\(words) words, \(lines) lines, \(t.count) characters"
        case "sort_lines":
            try require("text")
            return a["text"]!.components(separatedBy:"\n").sorted().joined(separator:"\n")
        case "dedupe_lines":
            try require("text")
            var saw: Set<String> = []
            return a["text"]!.components(separatedBy:"\n").filter { saw.insert($0).inserted }.joined(separator:"\n")
        case "replace_text":
            try require("text","find","replacement")
            let find = a["find"]!
            guard !find.isEmpty else { throw OneKitError.message("Find cannot be empty.") }
            let parts = a["text"]!.components(separatedBy:find)
            let replacement = a["replacement"]!
            let count = max(0,parts.count-1)
            guard count * replacement.utf8.count <= 16_000 else { throw OneKitError.message("Replacement is too large.") }
            return "\(count) matches. Preview only:\n" + parts.joined(separator:replacement)
        case "base64_encode":
            try require("text")
            return Data(a["text"]!.utf8).base64EncodedString()
        case "base64_decode":
            try require("text")
            guard let raw=Data(base64Encoded:a["text"]!), let out=String(data:raw,encoding:.utf8) else {
                throw OneKitError.message("Invalid Base64 or not UTF-8 text.")
            }
            return out
        case "parse_url":
            try require("url")
            guard let parts=URLComponents(string:a["url"]!), let scheme=parts.scheme?.lowercased(),
                  ["http","https"].contains(scheme),let host=parts.host,!host.isEmpty,
                  parts.user==nil,parts.password==nil else { throw OneKitError.message("Use an HTTP(S) URL without credentials.") }
            let parameters=parts.queryItems?.map(\.name).joined(separator:", ") ?? ""
            return "Scheme: \(scheme)\nHost: \(host)\nPath: \(parts.path)\nQuery keys: \(parameters)"
        case "csv_to_json":
            try require("document")
            let rows=try Self.csv(a["document"]!)
            guard let header=rows.first,!header.isEmpty,header.count<=60,
                  header.allSatisfy({ !$0.isEmpty }), Set(header).count==header.count,
                  rows.allSatisfy({ $0.count == header.count }) else { throw OneKitError.message("CSV header or row width is invalid.") }
            let table=rows.dropFirst().map { Dictionary(uniqueKeysWithValues:zip(header,$0)) }
            let raw=try JSONSerialization.data(withJSONObject:table,options:[.sortedKeys])
            guard raw.count<=16_000 else { throw OneKitError.message("Converted JSON exceeds the output limit.") }
            return String(decoding:raw,as:UTF8.self)
        default:
            if DeskCore.entries.contains(where:{$0.name==call.tool}) { return try desk.call(call) }
            return try UtilityCore.run(call)
        }
    }

    static func csv(_ s: String) throws -> [[String]] {
        let text = s.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        let chars = Array(text)
        var rows: [[String]] = [], fields: [String] = []
        var cell = "", quoted = false, closed = false, i = 0
        while i < chars.count {
            let c=chars[i]
            if quoted {
                if c == "\"" {
                    if i+1<chars.count && chars[i+1]=="\"" { cell.append(c);i+=1 }
                    else { quoted=false;closed=true }
                } else { cell.append(c) }
            } else if c == "," || c == "\n" {
                fields.append(cell);cell="";closed=false
                if c == "\n" { rows.append(fields);fields=[] }
            } else if c == "\"" && cell.isEmpty && !closed {
                quoted=true
            } else {
                guard !closed && c != "\"" else { throw OneKitError.message("Invalid CSV quote.") }
                cell.append(c)
            }
            i+=1
        }
        guard !quoted else { throw OneKitError.message("CSV quote was not closed.") }
        if !cell.isEmpty || !fields.isEmpty || closed { fields.append(cell);rows.append(fields) }
        return rows
    }
}
