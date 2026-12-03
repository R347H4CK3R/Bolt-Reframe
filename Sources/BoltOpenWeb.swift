import Foundation

enum BoltOpenWeb {
    /// Explicit handoff to the user's browser only. No history, attachments,
    /// credentials, model context, or memory are added to the query.
    static func url(for input: String, mode: BoltConnectionMode, includeAdultResults: Bool) -> URL? {
        let query=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard mode == .auto, !query.isEmpty, !query.utf8.contains(0) else { return nil }
        var parts=URLComponents()
        parts.scheme="https"
        parts.host="duckduckgo.com"
        parts.path="/"
        parts.queryItems=[
            URLQueryItem(name:"q",value:query),
            URLQueryItem(name:"kp",value:includeAdultResults ? "-2" : "-1")
        ]
        // A literal + must not become a space in form-style search parsing.
        parts.percentEncodedQuery=parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        return parts.url
    }
}
