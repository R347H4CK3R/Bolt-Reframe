import Foundation

enum BoltPeerError: LocalizedError {
    case badPair, badReply, keychain
    var errorDescription: String? {
        switch self {
        case .badPair: "Enter a complete .ts.net hostname and the peer's 64-character key."
        case .badReply: "The PC did not return a valid Bolt Peer reply."
        case .keychain: "Bolt could not save or remove the pairing in Keychain."
        }
    }
}

enum BoltPeerEndpoint: String {
    case status = "/v1/status"
    case actions = "/v1/actions"
}

enum BoltPeerAction: String, CaseIterable, Identifiable, Codable {
    case calculator = "open_calculator"
    case notepad = "open_notepad"
    var id: Self {self}
    var title: String {self == .calculator ? "Calculator" : "Notepad"}
}

struct BoltPeerIdentity: Codable {
    let host: String
    let key: String
    init(host value: String,key secret: String) throws {
        let value = value.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        let secret = secret.trimmingCharacters(in:.whitespacesAndNewlines)
        let labels = value.split(separator:".",omittingEmptySubsequences:false)
        let dns = #"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"#
        guard value.count <= 253, labels.count >= 4, labels.suffix(2).map(String.init) == ["ts","net"],
              labels.allSatisfy({$0.range(of:dns,options:.regularExpression) != nil}),
              secret.utf8.count == 64, secret.utf8.allSatisfy({(48...57).contains($0) || (97...102).contains($0)}) else {
            throw BoltPeerError.badPair
        }
        host = value
        key = secret
    }
    func url(for endpoint: BoltPeerEndpoint) -> URL? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = endpoint.rawValue
        return parts.url
    }
}
