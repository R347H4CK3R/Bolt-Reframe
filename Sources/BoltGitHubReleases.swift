import Foundation

enum BoltReleaseError: LocalizedError {
    case unverified
    var errorDescription: String? {
        "No stable public release could be verified. Check the repository name, connection, or GitHub's public limits."
    }
}

struct BoltRelease: Sendable {
    let tag: String
    let day: String
    let page: URL
}

struct BoltReleaseQuery: Sendable {
    let owner: String
    let repo: String

    static func parse(_ typed: String) -> Self? {
        let words = typed.split(whereSeparator: { $0.isWhitespace })
        let prefix = words.dropLast().map { $0.lowercased() }
        guard prefix == ["latest","release"] || prefix == ["latest","github","release"],
              let slug = words.last else {return nil}
        let pair = slug.split(separator:"/",omittingEmptySubsequences:false)
        let ownerRule = #"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?$"#
        let repoRule = #"^[A-Za-z0-9_.-]{1,100}$"#
        guard pair.count == 2,
              pair[0].range(of:ownerRule,options:.regularExpression) != nil,
              pair[1].range(of:repoRule,options:.regularExpression) != nil,
              pair[1] != ".", pair[1] != "..", !pair[1].lowercased().hasSuffix(".git") else {return nil}
        return .init(owner:String(pair[0]),repo:String(pair[1]))
    }

    var url: URL? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "api.github.com"
        parts.path = "/repos/\(owner)/\(repo)/releases/latest"
        return parts.url
    }

    private struct Payload: Decodable {
        let tag_name: String
        let published_at: String?
        let draft: Bool
        let prerelease: Bool
        let html_url: String
    }

    func decode(_ bytes:Data) throws -> BoltRelease {
        guard let item = try? JSONDecoder().decode(Payload.self,from:bytes),
              !item.draft, !item.prerelease, !item.tag_name.isEmpty, item.tag_name.count <= 200,
              !item.tag_name.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains),
              let date = item.published_at,
              ISO8601DateFormatter().date(from:date) != nil,
              let page = URLComponents(string:item.html_url), page.scheme == "https", page.host == "github.com",
              page.user == nil, page.password == nil, page.port == nil, page.query == nil, page.fragment == nil,
              let url = page.url else {throw BoltReleaseError.unverified}
        let fields = page.path.split(separator:"/",omittingEmptySubsequences:true)
        guard fields.count >= 5, fields[0].lowercased() == owner.lowercased(), fields[1].lowercased() == repo.lowercased(),
              fields[2] == "releases", fields[3] == "tag",
              fields.dropFirst(4).joined(separator:"/") == item.tag_name else {throw BoltReleaseError.unverified}
        return .init(tag:item.tag_name,day:String(date.prefix(10)),page:url)
    }
}
