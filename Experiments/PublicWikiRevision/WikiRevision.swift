import Foundation

enum WikiRevisionError: Error { case invalidPage, invalidBody, notSamePublicPage, invalidRevision }

struct WikiRevision: Equatable, Sendable {
    let pageID: Int64
    let revisionID: Int64
    let editedAt: Date

    static func metadataURL(pageID: Int64) throws -> URL {
        guard pageID > 0 else { throw WikiRevisionError.invalidPage }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "en.wikipedia.org"
        parts.path = "/w/api.php"
        parts.queryItems = [
            .init(name: "action", value: "query"), .init(name: "format", value: "json"),
            .init(name: "formatversion", value: "2"), .init(name: "pageids", value: String(pageID)),
            .init(name: "prop", value: "revisions"), .init(name: "rvprop", value: "ids|timestamp"),
            .init(name: "rvlimit", value: "1")
        ]
        guard let url = parts.url else { throw WikiRevisionError.invalidPage }
        return url
    }

    static func decode(pageID: Int64, body: Data) throws -> WikiRevision {
        _ = try metadataURL(pageID: pageID)
        guard body.count <= 32_768 else { throw WikiRevisionError.invalidBody }
        let reply = try JSONDecoder().decode(Reply.self, from: body)
        guard let pages = reply.query?.pages, pages.count == 1 else { throw WikiRevisionError.invalidBody }
        let page = pages[0]
        guard page.pageid == pageID, page.ns == 0, page.missing != true, page.invalid != true,
              let found = page.revisions, found.count == 1 else { throw WikiRevisionError.notSamePublicPage }
        let entry = found[0]
        let codec = ISO8601DateFormatter()
        codec.formatOptions = [.withInternetDateTime]
        guard entry.revid > 0, let date = codec.date(from: entry.timestamp),
              codec.string(from: date) == entry.timestamp else { throw WikiRevisionError.invalidRevision }
        return WikiRevision(pageID: pageID, revisionID: entry.revid, editedAt: date)
    }

    private struct Reply: Decodable {
        struct Query: Decodable {
            struct Page: Decodable {
                struct Rev: Decodable { let revid: Int64; let timestamp: String }
                let pageid: Int64?
                let ns: Int?
                let missing: Bool?
                let invalid: Bool?
                let revisions: [Rev]?
            }
            let pages: [Page]
        }
        let query: Query?
    }
}
