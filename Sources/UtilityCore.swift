import Foundation

enum UtilityCore {
    static let entries: [ToolManifest.Entry] = [
        .init(name:"convert_units",args:["value","from","to"]), .init(name:"add_days",args:["date","days"]),
        .init(name:"date_difference",args:["start","end"]), .init(name:"json_keys",args:["document"]),
        .init(name:"minify_json",args:["document"]), .init(name:"markdown_headings",args:["text"]),
        .init(name:"filter_lines",args:["text","needle"]), .init(name:"extract_urls",args:["text"]),
        .init(name:"uri_encode",args:["text"]), .init(name:"uri_decode",args:["text"])
    ]

    static func run(_ call: ToolCall) throws -> String {
        guard let schema=entries.first(where:{$0.name==call.tool}),
              Set(call.args.keys)==Set(schema.args) else { throw OneKitError.message("Tool not installed or arguments invalid.") }
        let a=call.args
        switch call.tool {
        case "convert_units":
            let value=a["value"]!
            guard value.range(of:#"^[+-]?[0-9]{1,12}(\.[0-9]{1,9})?$"#,options:.regularExpression) != nil,
                  let x=Double(value),x.isFinite else { throw OneKitError.message("Use a finite decimal value.") }
            let y=try convert(x,a["from"]!,a["to"]!)
            return String(format:"%.10g",locale:Locale(identifier:"en_US_POSIX"),y)+" "+a["to"]!
        case "add_days":
            let day=try date(a["date"]!)
            guard let n=Int(a["days"]!), (-36_500...36_500).contains(n),
                  let target=calendar.date(byAdding:.day,value:n,to:day) else { throw OneKitError.message("Use an integer between −36500 and 36500.") }
            let result=fmt.string(from:target)
            _=try date(result)
            return result
        case "date_difference":
            let start=try date(a["start"]!),end=try date(a["end"]!)
            guard let d=calendar.dateComponents([.day],from:start,to:end).day else {
                throw OneKitError.message("Unable to compare these dates.")
            }
            return "\(d) days"
        case "json_keys":
            let v=try JSONSerialization.jsonObject(with:Data(a["document"]!.utf8))
            guard let object=v as? [String:Any] else { throw OneKitError.message("Use a JSON object.") }
            return object.keys.sorted().joined(separator:"\n")
        case "minify_json":
            let v=try JSONSerialization.jsonObject(with:Data(a["document"]!.utf8),options:[.fragmentsAllowed])
            return String(decoding:try JSONSerialization.data(withJSONObject:v,options:[.fragmentsAllowed,.sortedKeys]),as:UTF8.self)
        case "markdown_headings":
            var result:[String]=[]
            var fenced=false
            for line in a["text"]!.components(separatedBy:"\n") {
                let clean=line.trimmingCharacters(in:.whitespaces)
                if clean.hasPrefix(String(repeating:Character(UnicodeScalar(96)),count:3)) || clean.hasPrefix("~~~") { fenced.toggle();continue }
                if fenced { continue }
                let level=clean.prefix(while:{$0=="#"}).count
                if (1...6).contains(level),clean.dropFirst(level).first==" " {
                    result.append(String(repeating:"  ",count:level-1)+clean.dropFirst(level+1))
                }
            }
            return result.isEmpty ? "No ATX headings." : result.prefix(80).joined(separator:"\n")
        case "filter_lines":
            let needle=a["needle"]!
            guard !needle.isEmpty else { throw OneKitError.message("Enter a search term.") }
            return a["text"]!.components(separatedBy:"\n").filter { $0.localizedCaseInsensitiveContains(needle) }.joined(separator:"\n")
        case "extract_urls":
            let text=a["text"]!
            let re=try NSRegularExpression(pattern:#"https?://[^\s<>()\"']+"#,options:.caseInsensitive)
            let span=NSRange(text.startIndex...,in:text)
            return re.matches(in:text,range:span).prefix(40).compactMap { match in
                Range(match.range,in:text).map { text[$0].trimmingCharacters(in:CharacterSet(charactersIn:".,;")) }
            }.joined(separator:"\n")
        case "uri_encode":
            let unreserved=CharacterSet(charactersIn:"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            return a["text"]!.addingPercentEncoding(withAllowedCharacters:unreserved) ?? ""
        case "uri_decode":
            guard let v=a["text"]!.removingPercentEncoding else { throw OneKitError.message("Invalid percent encoding.") }
            return v
        default:
            throw OneKitError.message("Tool not installed.")
        }
    }

    private static var calendar: Calendar {
        var c = Calendar(identifier:.gregorian)
        c.timeZone = TimeZone(secondsFromGMT:0)!
        return c
    }
    private static var fmt: DateFormatter {
        let r=DateFormatter()
        r.calendar=calendar;r.locale=Locale(identifier:"en_US_POSIX");r.timeZone=calendar.timeZone
        r.dateFormat="yyyy-MM-dd";r.isLenient=false
        return r
    }
    private static func date(_ text:String) throws -> Date {
        let f=fmt
        guard text.range(of:#"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#,options:.regularExpression) != nil,
              let d=f.date(from:text),f.string(from:d)==text else { throw OneKitError.message("Use a valid date in YYYY-MM-DD format.") }
        return d
    }
    private static func convert(_ x:Double,_ from:String,_ to:String) throws -> Double {
        let groups:[[String:Double]]=[
            ["mm":0.001,"cm":0.01,"m":1,"km":1000,"in":0.0254,"ft":0.3048,"yd":0.9144,"mi":1609.344],
            ["g":0.001,"kg":1,"oz":0.028349523125,"lb":0.45359237],
            ["ml":0.001,"L":1,"gal_us":3.785411784,"qt_us":0.946352946,"fl_oz_us":0.0295735295625],
            ["Pa":1,"kPa":1000,"bar":100000,"psi":6894.757293168],
            ["s":1,"min":60,"h":3600,"d":86400]
        ]
        for group in groups {
            if let a=group[from],let b=group[to] { return x*a/b }
        }
        if ["C","F","K"].contains(from),["C","F","K"].contains(to) {
            let c=from=="F" ? (x-32)*5/9 : from=="K" ? x-273.15 : x
            guard c >= -273.150000001 else { throw OneKitError.message("Temperature is below absolute zero.") }
            return to=="F" ? c*9/5+32 : to=="K" ? c+273.15 : c
        }
        throw OneKitError.message("Use matching dimensions: mm/cm/m/km/in/ft/yd/mi, g/kg/oz/lb, ml/L/gal_us/qt_us/fl_oz_us, Pa/kPa/bar/psi, s/min/h/d, or C/F/K.")
    }
}
