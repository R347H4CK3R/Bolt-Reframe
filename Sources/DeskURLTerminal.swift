import Foundation

/// Command parser only. Note contents are input data, never instructions.
enum DeskURLTerminal {
    enum Output: Equatable {
        case text(String), select(String), read(String), recipe(String), tool(String), plan(String), ask(String), research(String)
    }

    struct Error: LocalizedError {
        let detail: String
        var errorDescription: String? { detail }
        init(_ detail: String) { self.detail = detail }
    }

    static let help = """
    urls        List HTTP and HTTPS links in the open note.
    inspect 1   Show a link’s scheme, host and path without connecting.
    use 1       Select a link so you can copy it.
    read 1      Retrieve plain text from a public raw GitHub or Gist link in Auto.
    recipe 1    Fetch, validate and preview a local tool recipe from the link.
    tools       List Bolt’s built-in tools and their argument names.
    tool {…}    Run one built-in tool using {"tool":"…","args":{…}}.
    Use "$url" as a complete JSON argument to pass the selected link to a tool.
    ask …       Give Bolt a local goal. It picks tools and shows the results.
    research …  Look up Wikipedia in Auto and show linked sources.
    plan {…}    Run an approved version 1 recipe (up to eight local steps).
    Guest CPU programs still run separately below.
    """

    private static let linkPattern = #"https?://[^\s<>"'\x60]+"#
    private static let readHosts: Set<String> = ["raw.githubusercontent.com", "gist.githubusercontent.com"]

    static func links(in note: String) throws -> [String] {
        guard note.utf8.count <= 8_000 else { throw Error("Keep the active note under 8,000 bytes.") }
        let pattern = try NSRegularExpression(pattern: linkPattern, options: [.caseInsensitive])
        let range = NSRange(note.startIndex..., in: note)
        var links: [String] = []
        var seen = Set<String>()
        let pairs: [Character: Character] = [")": "(", "]": "[", "}": "{"]
        for match in pattern.matches(in: note, range: range) {
            guard let span = Range(match.range, in: note) else { continue }
            var value = String(note[span])
            while let last = value.last {
                let strayClose = pairs[last]
                let isUnmatched = strayClose.map { open in
                    value.filter { $0 == last }.count > value.filter { $0 == open }.count
                } ?? false
                if ".,;!".contains(last) || isUnmatched { value.removeLast() }
                else { break }
            }
            guard parts(value) != nil, seen.insert(value).inserted else { continue }
            links.append(value)
            if links.count == 32 { break }
        }
        return links
    }

    private static func parts(_ text: String) -> URLComponents? {
        guard text.utf8.count <= 2_048,
              !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              let value = URLComponents(string: text),
              ["http", "https"].contains(value.scheme?.lowercased() ?? ""),
              let host = value.host, !host.isEmpty,
              value.user == nil, value.password == nil,
              value.url != nil else { return nil }
        return value
    }

    static func publicTextURL(_ text: String) -> URL? {
        guard let value = parts(text), value.scheme == "https",
              readHosts.contains(value.host?.lowercased() ?? ""),
              value.port == nil, value.query == nil, value.fragment == nil,
              value.path.count > 1 else { return nil }
        return value.url
    }

    static func bind(_ args: [String: String], selectedURL: String?) throws -> [String: String] {
        guard args.values.contains("$url") else { return args }
        guard let selectedURL, parts(selectedURL) != nil else { throw Error("Select a link first, for example use 1.") }
        return args.mapValues { $0 == "$url" ? selectedURL : $0 }
    }

    static func run(_ input: String, note: String) throws -> Output {
        guard input.utf8.count <= 8_000 else { throw Error("That command exceeds 8,000 bytes.") }
        let command = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["ask ", "research "] where command.hasPrefix(prefix) {
            let goal = command.dropFirst(prefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !goal.isEmpty, goal.utf8.count <= (prefix == "ask " ? 850 : 350) else {
                throw Error("Enter a shorter goal after the command.")
            }
            return prefix == "ask " ? .ask(goal) : .research(goal)
        }
        if command.hasPrefix("plan ") { return .plan(String(command.dropFirst(5))) }
        if command.hasPrefix("tool ") {
            let json = String(command.dropFirst(5))
            guard !json.isEmpty else { throw Error("Enter one tool call as JSON.") }
            return .tool(json)
        }
        let tokens = command.split(whereSeparator: { $0.isWhitespace })
        guard let verb = tokens.first?.lowercased() else { throw Error("Enter a command, or type help.") }
        if verb == "help" && tokens.count == 1 { return .text(help) }
        guard ["urls","inspect","use","read","recipe"].contains(verb) else { throw Error("Unknown command. Type help.") }
        let found = try links(in: note)
        if verb == "urls" && tokens.count == 1 {
            return .text(found.isEmpty ? "No links in this note."
                         : found.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
        }
        guard verb != "urls", tokens.count == 2, let n = Int(tokens[1]), n > 0, n <= found.count else {
            throw Error("Use a link number from urls, for example use 1.")
        }
        let value = found[n - 1]
        switch verb {
        case "use": return .select(value)
        case "read", "recipe":
            guard publicTextURL(value) != nil else {
                throw Error("Read needs a public raw GitHub or Gist HTTPS URL with no query or credentials.")
            }
            return verb == "recipe" ? .recipe(value) : .read(value)
        default:
            guard let p = parts(value), let host = p.host, let scheme = p.scheme else { throw Error("Invalid link.") }
            return .text("Scheme: \(scheme)\nHost: \(host)\nPath: \(p.path.isEmpty ? "/" : p.path)")
        }
    }
}
