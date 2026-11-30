import Foundation
import CryptoKit

struct ToolDataSource: Equatable, Sendable {
    let url: URL
    let sha256: String

    init?(url: URL, sha256: String) {
        let bytes = sha256.utf8
        guard Self.isCleanHTTPS(url), url.pathExtension == "json",
              bytes.count == 64, bytes.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { return nil }
        self.url = url
        self.sha256 = sha256
    }

    fileprivate static func isCleanHTTPS(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == "https", let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil, components.port == nil,
              components.query == nil, components.fragment == nil
        else { return false }
        return true
    }
}

struct ToolPresetPack: Decodable, Sendable {
    struct Entry: Decodable, Sendable {
        let title: String
        let tool: String
    }
    let version: Int
    let entries: [Entry]
}

struct CapabilityRouter: Sendable {
    enum Route: Equatable, Sendable {
        case builtIn(String)
        case verifiedData(ToolDataSource)
        case manualAppStore(URL)
        case unavailable
    }

    enum PackError: Error, Sendable {
        case denied, oversized, digestMismatch, invalidPack
    }

    static let maximumPackBytes = 65_536
    private let builtIn: Set<String>
    private let presetSources: [String: ToolDataSource]
    private let handoffs: [String: URL]

    /// Only initialize from the installed app's compiled/reviewed catalog, never model or network output.
    init(builtIn: Set<String>, presetSources: [String: ToolDataSource], handoffs: [String: String]) {
        self.builtIn = builtIn
        self.presetSources = presetSources
        self.handoffs = handoffs.compactMapValues { address in
            guard let url = URL(string: address), ToolDataSource.isCleanHTTPS(url),
                  url.host == "apps.apple.com",
                  url.lastPathComponent.range(of: "^id[0-9]+$", options: .regularExpression) != nil
            else { return nil }
            return url
        }
    }

    func resolve(_ id: String) -> Route {
        if builtIn.contains(id) { return .builtIn(id) }
        if let source = presetSources[id] { return .verifiedData(source) }
        if let url = handoffs[id] { return .manualAppStore(url) }
        return .unavailable
    }

    func verifyPack(_ data: Data, source: ToolDataSource) throws -> ToolPresetPack {
        guard presetSources.values.contains(source) else { throw PackError.denied }
        guard !data.isEmpty, data.count <= Self.maximumPackBytes else { throw PackError.oversized }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == source.sha256 else { throw PackError.digestMismatch }
        let pack = try JSONDecoder().decode(ToolPresetPack.self, from: data)
        guard pack.version == 1, (1...24).contains(pack.entries.count),
              pack.entries.allSatisfy({ entry in
                  Self.presetSafeTools.contains(entry.tool) && builtIn.contains(entry.tool) &&
                  (1...80).contains(entry.title.count) &&
                  !entry.title.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) &&
                  !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              }) else { throw PackError.invalidPack }
        return pack
    }

    /// Only presentation metadata for existing pure, argument-validated transforms is accepted.
    private static let presetSafeTools: Set<String> = [
        "format_json", "minify_json", "dedupe_lines", "sort_lines", "normalize_whitespace",
        "text_stats", "markdown_headings", "line_numbers", "create_slug"
    ]
}

/// Downloads are never invoked by model output. Call only from visible approved-download UI and
/// preserve the user's online/offline setting. Returning typed data avoids handing files to an executor.
struct CapabilityDataDownloader {
    let router: CapabilityRouter

    func fetchApprovedPack(_ id: String, allowsNetwork: Bool) async throws -> Data {
        guard allowsNetwork, case let .verifiedData(source) = router.resolve(id) else {
            throw CapabilityRouter.PackError.denied
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 25
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: source.url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == source.url, ["application/json", "text/plain"].contains(http.mimeType ?? "")
        else { throw CapabilityRouter.PackError.denied }
        guard http.expectedContentLength <= Int64(CapabilityRouter.maximumPackBytes) else {
            throw CapabilityRouter.PackError.oversized
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < CapabilityRouter.maximumPackBytes else { throw CapabilityRouter.PackError.oversized }
            data.append(byte)
        }
        _ = try router.verifyPack(data, source: source)
        return data
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}
