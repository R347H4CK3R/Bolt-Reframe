import Foundation
import AVFoundation
import Combine

private final class BoltNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
}

// AVAssetTrack is not Sendable in Swift 6. Keep all track objects within
// nonisolated validation; the main-actor network service only gets success/error.
private func verifyLocalVideoTracks(at file: URL) async throws {
    let asset=AVURLAsset(url:file)
    guard !(try await asset.loadTracks(withMediaType:.video)).isEmpty else { throw BoltVideoSaveError.server }
    guard !(try await asset.loadTracks(withMediaType:.audio)).isEmpty else { throw BoltVideoSaveError.audio }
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

    func checkForBoltUpdate(_ installed: BoltUpdateCatalog.Installed, iOS: String) async throws -> BoltUpdateCatalog.Outcome {
        guard mode == .auto else { throw BoltConnectionError.offline }
        guard installed.canCheck else { throw BoltUpdateCatalog.Failure.unsupportedInstallation }
        let endpoint = BoltUpdateCatalog.catalogURL
        var request = URLRequest(url: endpoint)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let payload = try await fetch(request, maxBytes: BoltUpdateCatalog.maximumBytes, requiredFinalURL: endpoint)
        return try BoltUpdateCatalog.result(in: payload, installed: installed, iOS: iOS)
    }

    func latestPublicRelease(_ query: BoltReleaseQuery) async throws -> BoltRelease {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--bolt-release-delayed-fixture") {
            let delay = Task<Void, Error> { try await Task.sleep(for:.seconds(10)) }
            defer { delay.cancel() }
            let token = try gate.begin { delay.cancel() }
            defer { gate.end(token) }
            try await delay.value
            try gate.assertCurrent(token)
            throw BoltConnectionError.response
        }
        #endif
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

    // These routes are called only by the visible, user-initiated Video Download UI.
    func videoCandidates(at page: URL) async throws -> [URL] {
        guard mode == .auto else { throw BoltConnectionError.offline }
        guard BoltMediaSource.permitted(page) else { throw BoltConnectionError.response }
        if BoltMediaSource.isVideoFile(page) { return [page] }
        var request=URLRequest(url:page)
        request.setValue("text/html",forHTTPHeaderField:"Accept")
        let payload=try await fetch(request,maxBytes:BoltMediaSource.maximumPageBytes)
        guard let html=String(data:payload,encoding:.utf8) else { throw BoltConnectionError.response }
        return BoltMediaSource.candidates(in:html,at:page)
    }

    func saveVideoWithAudio(_ url: URL, progress: (Int, Int?) -> Void) async throws -> URL {
        guard mode == .auto else { throw BoltConnectionError.offline }
        guard BoltMediaSource.isVideoFile(url) else { throw BoltConnectionError.response }
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false
        config.httpCookieStorage=nil
        config.urlCredentialStorage=nil
        config.urlCache=nil
        config.timeoutIntervalForRequest=20
        config.timeoutIntervalForResource=180
        let session=URLSession(configuration:config,delegate:BoltNoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let token=try gate.begin { session.invalidateAndCancel() }
        defer { gate.end(token) }
        let allowed=["video/mp4","video/quicktime","video/x-m4v","application/octet-stream"]
        let (stream,response)=try await session.bytes(from:url)
        try gate.assertCurrent(token)
        guard let http=response as? HTTPURLResponse, http.statusCode==200,
              let mime=http.mimeType?.lowercased(), allowed.contains(mime),
              http.expectedContentLength <= Int64(BoltMediaSource.maximumMovieBytes)
        else { throw BoltVideoSaveError.server }
        let expected=http.expectedContentLength>0 ? Int(http.expectedContentLength) : nil
        let file=FileManager.default.temporaryDirectory.appendingPathComponent("Bolt-Video-\(UUID().uuidString)."+url.pathExtension)
        guard FileManager.default.createFile(atPath:file.path,contents:nil,attributes:[.protectionKey:FileProtectionType.complete])
        else { throw BoltVideoSaveError.server }
        var success=false
        defer { if !success { try? FileManager.default.removeItem(at:file) } }
        let out=try FileHandle(forWritingTo:file)
        defer { try? out.close() }
        var count=0
        var chunk=Data()
        let stride=262_144
        chunk.reserveCapacity(stride)
        for try await byte in stream {
            count += 1
            guard count<=BoltMediaSource.maximumMovieBytes else { throw BoltVideoSaveError.server }
            chunk.append(byte)
            if chunk.count==stride {
                try gate.assertCurrent(token)
                try out.write(contentsOf:chunk)
                chunk.removeAll(keepingCapacity:true)
                progress(count,expected)
            }
        }
        try gate.assertCurrent(token)
        if !chunk.isEmpty { try out.write(contentsOf:chunk) }
        guard count>0, expected == nil || expected == count else { throw BoltVideoSaveError.server }
        try out.close()
        try await verifyLocalVideoTracks(at:file)
        try gate.assertCurrent(token)
        progress(count,expected)
        success=true
        return file
    }

    private func fetch(_ request: URLRequest, maxBytes: Int, acceptedCodes: Set<Int> = [200],
                       requiredFinalURL: URL? = nil) async throws -> Data {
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
                  requiredFinalURL == nil || http.url == requiredFinalURL,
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
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--bolt-wiki-no-connection-fixture") { throw URLError(.notConnectedToInternet) }
        if args.contains("--bolt-wiki-delayed-fixture") {
            try await Task.sleep(for:.seconds(3))
            return [BoltReference(id:245, title:"Delayed fixture only", excerpt:"Synthetic response. No website was contacted.",
                                  url:URL(string:"https://en.wikipedia.org/?curid=245")!)]
        }
        #endif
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

enum BoltVideoSaveError: LocalizedError {
    case server, audio
    var errorDescription: String? {
        switch self {
        case .server: "This link did not provide a supported, complete video file. It may need a browser or permission."
        case .audio: "The file has no audio track. Bolt did not keep it."
        }
    }
}
