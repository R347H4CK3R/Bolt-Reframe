import Foundation

// Isolated client for the private Bolt inbox. Deliberately separate from PC control.
struct BoltSyncMessage: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let sender: String
    let text: String
    let seq: Int
}

enum BoltSyncError: Error, LocalizedError {
    case configuration, invalidMessage, invalidReply, tooLarge, rejected(Int)
    var errorDescription: String? {
        switch self {
        case .configuration: return "Enter a private HTTPS relay address and its iPhone pairing token."
        case .invalidMessage: return "Enter a message under 4,096 UTF-8 bytes."
        case .invalidReply: return "Bolt received an invalid reply from the relay."
        case .tooLarge: return "The relay response exceeded the size limit."
        case .rejected(let code): return "The relay couldn’t complete this request (HTTP \(code))."
        }
    }
}

private final class BoltNoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

actor BoltCrossDeviceClient {
    private struct SendBody: Encodable {
        let id: String
        let sender = "iphone"
        let text: String
    }
    private struct SendReply: Decodable { let message: BoltSyncMessage }
    private struct PollReply: Decodable { let messages: [BoltSyncMessage] }
    private let base: URLComponents
    private let credential: String
    private let session: URLSession

    init(origin: String, credential: String) throws {
        let clean = origin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URLComponents(string: clean),
              url.scheme == "https", let host = url.host?.lowercased(),
              host.hasSuffix(".ts.net"), host.split(separator: ".").count >= 4,
              host.range(of: #"^[a-z0-9.-]+$"#, options: .regularExpression) != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/", url.port == nil || url.port == 443,
              credential.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) != nil,
              credential.utf8.count == 64 else { throw BoltSyncError.configuration }
        self.base = url
        self.credential = credential
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 20
        self.session = URLSession(configuration: configuration, delegate: BoltNoRedirects(), delegateQueue: nil)
    }

    func send(text: String, id: UUID) async throws -> BoltSyncMessage {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= 4096 else { throw BoltSyncError.invalidMessage }
        let key = id.uuidString.lowercased()
        var request = try makeRequest()
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(SendBody(id: key, text: text))
        let reply = try await decode(SendReply.self, request, accepting: [200, 201]).message
        guard reply.id == key, reply.sender == "iphone", reply.seq > 0, reply.text == text else {
            throw BoltSyncError.invalidReply
        }
        return reply
    }

    func poll(after: Int) async throws -> [BoltSyncMessage] {
        guard after >= 0 else { throw BoltSyncError.invalidReply }
        let request = try makeRequest(query: [URLQueryItem(name: "after", value: String(after)),
                                               URLQueryItem(name: "limit", value: "50")])
        let messages = try await decode(PollReply.self, request, accepting: [200]).messages
        guard messages.count <= 50 else { throw BoltSyncError.invalidReply }
        var latest = after
        for item in messages {
            guard item.seq > latest, UUID(uuidString: item.id)?.uuidString.lowercased() == item.id,
                  item.sender == "iphone" || item.sender == "android",
                  item.text.utf8.count <= 4096 else { throw BoltSyncError.invalidReply }
            latest = item.seq
        }
        return messages
    }

    private func makeRequest(query: [URLQueryItem]? = nil) throws -> URLRequest {
        var components = base
        components.path = "/v1/messages"
        components.queryItems = query
        guard let url = components.url else { throw BoltSyncError.configuration }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.setValue("Bearer " + credential, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func decode<T: Decodable>(_ type: T.Type, _ request: URLRequest,
                                       accepting: Set<Int>) async throws -> T {
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw BoltSyncError.invalidReply }
        guard accepting.contains(response.statusCode) else { throw BoltSyncError.rejected(response.statusCode) }
        guard response.mimeType == "application/json" else { throw BoltSyncError.invalidReply }
        guard response.expectedContentLength <= 262144 else { throw BoltSyncError.tooLarge }
        var buffer = Data()
        for try await byte in bytes {
            guard buffer.count < 262144 else { throw BoltSyncError.tooLarge }
            buffer.append(byte)
        }
        do { return try JSONDecoder().decode(type, from: buffer) }
        catch { throw BoltSyncError.invalidReply }
    }
}
