import Foundation

enum BoltMediaSource {
    static let maximumPageBytes = 524_288
    static let maximumMovieBytes = 300_000_000
    private static let mediaExtensions: Set<String> = ["mp4","mov","m4v"]

    static func address(for request: String) -> URL? {
        let value=request.trimmingCharacters(in:.whitespacesAndNewlines)
        guard value.utf8.count <= 900,
              let pattern=try? NSRegularExpression(pattern:#"^download (?:a |the )?video(?: with audio)? from ([^\s]+)$"#,options:.caseInsensitive),
              let m=pattern.firstMatch(in:value,range:NSRange(value.startIndex...,in:value)),
              let range=Range(m.range(at:1),in:value) else { return nil }
        return enteredURL(String(value[range]))
    }

    static func enteredURL(_ raw: String) -> URL? {
        let s=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !s.isEmpty, s.utf8.count <= 4096,
              !s.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) else { return nil }
        let text=s.contains("://") ? s : "https://"+s
        guard let u=URL(string:text), permitted(u) else { return nil }
        return u
    }

    static func permitted(_ url: URL) -> Bool {
        guard let c=URLComponents(url:url,resolvingAgainstBaseURL:true), c.scheme=="https",
              c.user==nil, c.password==nil, c.port==nil,
              let h=c.host?.lowercased(),
              h.range(of:#"^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?\.[a-z][a-z0-9-]{1,62}$"#,options:.regularExpression) != nil,
              ![".local",".localhost",".internal",".test",".invalid",".home",".onion"].contains(where:{h.hasSuffix($0)}),
              !h.contains(".."), url.absoluteString.utf8.count <= 4096 else { return false }
        return true
    }

    static func isVideoFile(_ url: URL) -> Bool {
        permitted(url) && mediaExtensions.contains(url.pathExtension.lowercased())
    }

    static func candidates(in raw: String, at page: URL) -> [URL] {
        guard permitted(page), raw.utf8.count <= maximumPageBytes else { return [] }
        let html=raw.replacingOccurrences(of:#"(?s)<!--.*?-->|<(script|style|template|iframe)\b[^>]*>.*?</\1\s*>"#,
                                          with:"",options:[.regularExpression,.caseInsensitive])
        var values:[URL]=[]
        func matches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
            guard let re=try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive,.dotMatchesLineSeparators]) else { return [] }
            return re.matches(in:text,range:NSRange(text.startIndex...,in:text))
        }
        func group(_ r: NSTextCheckingResult,_ n: Int,_ text:String) -> String? {
            Range(r.range(at:n),in:text).map { String(text[$0]) }
        }
        func attr(_ name: String,_ tag:String) -> String? {
            let pattern="(?:^|\\s)"+name+#"\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>"']+))"#
            guard let m=matches(pattern,in:tag).first else { return nil }
            return group(m,1,tag) ?? group(m,2,tag) ?? group(m,3,tag)
        }
        func add(_ text: String?) {
            guard values.count<8, let text else { return }
            let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
                .replacingOccurrences(of:"&amp;",with:"&")
            guard !value.isEmpty, !value.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains),
                  let url=URL(string:value,relativeTo:page)?.absoluteURL, isVideoFile(url),
                  !values.contains(url) else { return }
            values.append(url)
        }
        for m in matches(#"<video\b([^>]*)(?:>(.*?)</video\s*>|/>)"#,in:html) {
            add(group(m,1,html).flatMap { attr("src",$0) })
            if let children=group(m,2,html) {
                for child in matches(#"<source\b([^>]*)>"#,in:children) {
                    add(group(child,1,children).flatMap { attr("src",$0) })
                }
            }
        }
        for m in matches(#"<meta\b([^>]*)>"#,in:html) {
            guard let meta=group(m,1,html),
                  let key=(attr("property",meta) ?? attr("name",meta))?.lowercased(),
                  ["og:video","og:video:url","og:video:secure_url"].contains(key) else { continue }
            add(attr("content",meta))
        }
        return values
    }
}
