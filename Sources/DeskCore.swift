import Foundation

struct DeskCore: Sendable {
    let folder: URL
    static let entries: [ToolManifest.Entry] = [
        .init(name:"desk_list_notes",args:[]),.init(name:"desk_read_note",args:["name"]),
        .init(name:"desk_preview_note",args:["name","text"]),.init(name:"desk_run_program",args:["program"]),
        .init(name:"line_numbers",args:["text"]),.init(name:"normalize_whitespace",args:["text"]),
        .init(name:"json_get",args:["document","key"]),.init(name:"csv_column",args:["document","column"]),
        .init(name:"seconds_hms",args:["seconds"]),.init(name:"create_slug",args:["text"])
    ]
    static let help = """
    OneKit virtual desk CPU
    One instruction per line. Integers only; no host commands, networking, or file instructions.
    PUSH 12    push an integer
    ADD SUB MUL DIV  operate on the two top stack values
    DUP DROP  duplicate or remove the top value
    PRINT     show the top value
    Lines starting with # are comments.
    """
    static let sample = "PUSH 12\nPUSH 8\nMUL\nPRINT"
    static let sizeLimit = 8_000

    static func noteName(_ raw:String) throws -> String {
        guard raw.range(of:#"^[A-Za-z0-9][A-Za-z0-9 _-]{0,39}$"#,options:.regularExpression) != nil else {
            throw OneKitError.message("Use 1–40 letters, numbers, spaces, hyphens or underscores for the note name.")
        }
        return raw
    }
    func url(_ name:String) throws -> URL { folder.appendingPathComponent(try Self.noteName(name)+".txt") }
    func notes() throws -> [String] {
        guard FileManager.default.fileExists(atPath:folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles])
            .filter { u in
                 guard u.pathExtension=="txt",let p=try? u.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]) else {return false}
                 return p.isRegularFile==true && p.isSymbolicLink != true
            }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }
    func read(_ name:String) throws -> String {
        let target=try url(name)
        guard try notes().contains(name) else { throw OneKitError.message("That note is not in the virtual desk.") }
        let handle=try FileHandle(forReadingFrom:target)
        defer { try? handle.close() }
        let d=try handle.read(upToCount:Self.sizeLimit+1) ?? Data()
        guard d.count<=Self.sizeLimit,let text=String(data:d,encoding:.utf8) else {throw OneKitError.message("This note is not supported UTF-8 text.")}
        return text
    }
    func saveFromUser(_ name:String,_ text:String) throws {
        let target=try url(name)
        let data=Data(text.utf8)
        guard data.count<=Self.sizeLimit else { throw OneKitError.message("Notes can use up to 8,000 bytes.") }
        let exists=try notes().contains(name)
        if !exists,try notes().count>=50 { throw OneKitError.message("The desk is limited to 50 notes.") }
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        guard !FileManager.default.fileExists(atPath:target.path) || exists else { throw OneKitError.message("Unsafe note location.") }
        try data.write(to:target,options:.atomic)
    }

    func call(_ call:ToolCall) throws -> String {
        guard let spec=Self.entries.first(where:{$0.name==call.tool}),Set(spec.args)==Set(call.args.keys) else {
            throw OneKitError.message("Tool not installed or arguments invalid.")
        }
        let a=call.args
        switch call.tool {
        case "desk_list_notes":
            return try notes().joined(separator:"\n")
        case "desk_read_note":
            return try read(a["name"]!)
        case "desk_preview_note":
            return "Preview only (not saved): "+(try Self.noteName(a["name"]!))+"\n"+a["text"]!
        case "desk_run_program":
            return try Self.execute(a["program"]!)
        case "line_numbers":
            return a["text"]!.components(separatedBy:"\n").prefix(300).enumerated()
                .map { "\($0.offset+1): \($0.element)" }.joined(separator:"\n")
        case "normalize_whitespace":
            return a["text"]!.split(whereSeparator: \.isWhitespace).joined(separator:" ")
        case "json_get":
            let o=try JSONSerialization.jsonObject(with:Data(a["document"]!.utf8))
            guard let dict=o as? [String:Any],let v=dict[a["key"]!] else {throw OneKitError.message("Top-level JSON key not found.")}
            let d=try JSONSerialization.data(withJSONObject:v,options:[.fragmentsAllowed,.sortedKeys])
            return String(decoding:d,as:UTF8.self)
        case "csv_column":
            let rows=try ToolCore.csv(a["document"]!)
            guard let h=rows.first,h.filter({$0==a["column"]!}).count==1,
                  let n=h.firstIndex(of:a["column"]!),rows.allSatisfy({$0.count==h.count}) else {
                throw OneKitError.message("CSV column is missing, ambiguous, or malformed.")
            }
            return rows.dropFirst().prefix(300).map {$0[n]}.joined(separator:"\n")
        case "seconds_hms":
            guard let sec=Int(a["seconds"]!), sec>=0,sec<=359_999_999 else {throw OneKitError.message("Use non-negative whole seconds.")}
            return String(format:"%02d:%02d:%02d",sec/3600,(sec/60)%60,sec%60)
        case "create_slug":
            let text=a["text"]!.folding(options:[.diacriticInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US_POSIX")).lowercased()
            let slug=text.replacingOccurrences(of:"[^a-z0-9]+",with:"-",options:.regularExpression)
                .trimmingCharacters(in:CharacterSet(charactersIn:"-"))
            guard !slug.isEmpty else {throw OneKitError.message("No letters or digits to slugify.")}
            return String(slug.prefix(180))
        default: throw OneKitError.message("Unsupported desk command.")
        }
    }

    static func execute(_ program:String) throws -> String {
        let code=program.components(separatedBy:.newlines)
        guard program.utf8.count<=sizeLimit,code.count<=128 else {
            throw OneKitError.message("The virtual CPU supports up to 128 instructions.")
        }
        var stack:[Int64]=[]
        var out:[String]=[]
        for (n,raw) in code.enumerated() {
            let line=raw.trimmingCharacters(in:.whitespaces)
            if line.isEmpty || line.hasPrefix("#") {continue}
            let t=line.split(whereSeparator: \.isWhitespace)
            func fail(_ detail:String) -> OneKitError { .message("Virtual desk line \(n+1): "+detail) }
            switch t[0].uppercased() {
            case "PUSH":
                guard t.count==2,let x=Int64(t[1]),stack.count<64 else {throw fail("Expected an integer and an available stack slot.")}
                stack.append(x)
            case "DUP":
                guard t.count==1,let x=stack.last,stack.count<64 else {throw fail("Cannot duplicate the top value.")}
                stack.append(x)
            case "DROP":
                guard t.count==1,stack.popLast() != nil else {throw fail("Empty stack or extra args.")}
            case "PRINT":
                guard t.count==1,let x=stack.last,out.count<64 else {throw fail("Nothing to print, or the output limit was reached.")}
                out.append(String(x))
            case "ADD","SUB","MUL","DIV":
                guard t.count==1,let b=stack.popLast(),let a=stack.popLast() else {throw fail("Two stack values are required.")}
                let r:(partialValue:Int64,overflow:Bool)
                switch t[0].uppercased() {
                case "ADD": r=a.addingReportingOverflow(b)
                case "SUB": r=a.subtractingReportingOverflow(b)
                case "MUL": r=a.multipliedReportingOverflow(by:b)
                default:
                    guard b != 0 else {throw fail("Cannot divide by zero.")}
                    r=a.dividedReportingOverflow(by:b)
                }
                guard !r.overflow else {throw fail("64-bit integer overflow.")}
                stack.append(r.partialValue)
            default: throw fail("Unknown instruction. No system commands are accepted.")
            }
        }
        return out.isEmpty ? "No printed output." : out.joined(separator:"\n")
    }
}
