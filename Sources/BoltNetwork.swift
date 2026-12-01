import Foundation
import Combine

private final class BoltNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
}

@MainActor
final class BoltNetwork: ObservableObject {
    private let gate: BoltConnectionGate
    @Published private(set) var mode: BoltConnectionMode
    @Published private(set) var generation = UUID()

    init() {
        let gate = BoltConnectionGate()
        self.gate = gate
        mode = gate.mode
    }

    func set(_ value: BoltConnectionMode) {
        guard mode != value else { return }
        gate.set(value)
        mode = value
        generation = UUID()
    }

    func json(_ request: URLRequest, maxBytes: Int) async throws -> Data {
        guard mode == .auto else { throw BoltConnectionError.offline }
        guard let url = request.url, url.scheme == "https",
              url.user == nil, url.password == nil, url.port == nil,
              ["raw.githubusercontent.com","en.wikipedia.org","api.github.com"].contains(url.host?.lowercased() ?? ""),
              maxBytes > 0, maxBytes <= (url.host == "api.github.com" ? 262_144 : 65_536) else { throw BoltConnectionError.response }
        return try await fetch(request,maxBytes:maxBytes)
    }

    func latestPublicRelease(_ query: BoltReleaseQuery) async throws -> BoltRelease {
        guard let url = query.url else {throw BoltReleaseError.unverified}
        var request = URLRequest(url:url)
        request.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
        request.setValue("2026-03-10",forHTTPHeaderField:"X-GitHub-Api-Version")
        request.setValue("BoltReframe/0.1.6 (https://github.com/R347H4CK3R/Bolt-Reframe)",forHTTPHeaderField:"User-Agent")
        return try query.decode(await json(request,maxBytes:262_144))
    }

    func latestArticleRevision(_ pageID: Int64) async throws -> WikiRevision {
        let url = try WikiRevision.metadataURL(pageID: pageID)
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("BoltReframe (https://github.com/R347H4CK3R/Bolt-Reframe)", forHTTPHeaderField: "User-Agent")
        return try WikiRevision.decode(pageID: pageID, body: await json(request, maxBytes: 32_768))
    }

    func publicDeskText(_ url: URL) async throws -> String {
        guard mode == .auto else { throw BoltConnectionError.offline }
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false), c.scheme == "https",
              ["raw.githubusercontent.com", "gist.githubusercontent.com"].contains(c.host?.lowercased() ?? ""),
              c.user == nil, c.password == nil, c.port == nil, c.query == nil, c.fragment == nil,
              c.path.count > 1 else { throw BoltConnectionError.response }
        var request = URLRequest(url: url)
        request.setValue("text/plain", forHTTPHeaderField: "Accept")
        let bytes = try await fetch(request, maxBytes: 16_384)
        guard let text = String(data: bytes, encoding: .utf8),
              !text.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0) && !["\n", "\r", "\t"].contains(String($0))
              }) else { throw BoltConnectionError.response }
        return text
    }

    func peerJSON(_ pair: BoltPeerIdentity, action: String? = nil) async throws -> Data {
        guard mode == .auto else { throw BoltConnectionError.offline }
        let verified = try BoltPeerIdentity(host:pair.host,key:pair.key)
        guard let url = verified.url(for:action == nil ? .status : .actions) else { throw BoltPeerError.badPair }
        var request = URLRequest(url:url)
        request.setValue("Bearer " + verified.key,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        if let action {
            request.httpMethod = "POST"
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.httpBody = try JSONEncoder().encode(["action":action,"request_id":UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()])
        }
        return try await fetch(request,maxBytes:65_536)
    }

    func peerPairingJSON(_ target: BoltPeerIdentity, ticketID: String? = nil) async throws -> Data {
        guard mode == .auto else { throw BoltConnectionError.offline }
        let checked = try BoltPeerIdentity(host: target.host, key: target.key)
        guard let url = checked.url(for: ticketID == nil ? .pairRequest : .pairClaim) else {
            throw BoltPeerError.badPair
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var fields = ["proof": checked.key,
                      "request_id": UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()]
        if let ticketID { fields["ticket_id"] = ticketID }
        request.httpBody = try JSONEncoder().encode(fields)
        return try await fetch(request, maxBytes: 1_024,
                               acceptedCodes: ticketID == nil ? [201] : [200, 202])
    }

    private func fetch(_ request: URLRequest, maxBytes: Int, acceptedCodes: Set<Int> = [200]) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 7
        config.timeoutIntervalForResource = 10
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration:config,delegate:BoltNoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let token = try gate.begin { session.invalidateAndCancel() }
        defer { gate.end(token) }
        do {
            let (stream, response) = try await session.bytes(for:request)
            try gate.assertCurrent(token)
            guard let http = response as? HTTPURLResponse, acceptedCodes.contains(http.statusCode),
                  http.expectedContentLength <= Int64(maxBytes) else { throw BoltConnectionError.response }
            var bytes = Data()
            for try await byte in stream {
                if bytes.count >= maxBytes { throw BoltConnectionError.response }
                bytes.append(byte)
            }
            try gate.assertCurrent(token)
            return bytes
        } catch {
            try gate.assertCurrent(token)
            throw error
        }
    }
}

struct BoltReference: Identifiable, Sendable {
    let id: Int
    let title: String
    let excerpt: String
    let url: URL

    var articlePageID: Int64? {
        guard id > 0, url.absoluteString == "https://en.wikipedia.org/?curid=\(id)" else { return nil }
        return Int64(id)
    }
}

enum BoltReferenceSearch {
    private struct Reply: Decodable {
        struct Query: Decodable {
            struct Page: Decodable {
                let pageid: Int
                let ns: Int
                let index: Int?
                let title: String
                let extract: String?
            }
            let pages: [Page]
        }
        let query: Query?
    }

    @MainActor
    static func lookup(_ text: String, through network: BoltNetwork) async throws -> [BoltReference] {
        let q = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty, q.count <= 350 else { throw BoltConnectionError.response }
        var route = URLComponents()
        route.scheme = "https"
        route.host = "en.wikipedia.org"
        route.path = "/w/api.php"
        route.queryItems = [("action","query"),("generator","search"),("gsrnamespace","0"),
                            ("gsrsearch",q),("gsrlimit","4"),("prop","extracts"),("exintro","1"),
                            ("explaintext","1"),("exchars","700"),("format","json"),("formatversion","2")]
            .map { URLQueryItem(name:$0.0,value:$0.1) }
        guard let url = route.url else { throw BoltConnectionError.response }
        var request = URLRequest(url:url)
        request.setValue("BoltReframe/0.1.6 (https://github.com/R347H4CK3R/Bolt-Reframe)",forHTTPHeaderField:"User-Agent")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        return try decode(await network.json(request,maxBytes:65_536))
    }

    static func decode(_ bytes: Data) throws -> [BoltReference] {
        let response = try JSONDecoder().decode(Reply.self,from:bytes)
        let pages = response.query?.pages ?? []
        return Array(pages.sorted { ($0.index ?? .max) < ($1.index ?? .max) }.compactMap { page -> BoltReference? in
            guard page.ns == 0, page.pageid > 0,
                  let info = page.extract?.trimmingCharacters(in:.whitespacesAndNewlines), !info.isEmpty,
                  let url = URL(string:"https://en.wikipedia.org/?curid=\(page.pageid)") else { return nil }
            return BoltReference(id:page.pageid,title:String(page.title.prefix(120)),
                                 excerpt:String(info.prefix(510)),url:url)
        }.prefix(3))
    }
}
