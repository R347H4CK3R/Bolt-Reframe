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
    case pairRequest = "/v1/pair/request"
    case pairClaim = "/v1/pair/claim"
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

struct BoltPeerDisplayAction: Decodable, Identifiable {
    let id: String
    let title: String

    var validExtension: Bool {
        let safe = id == "paint" || id == "character_map" ||
            id.range(of: #"^local_[a-z][a-z0-9_-]{1,39}$"#, options: .regularExpression) != nil
        return safe && (1...80).contains(title.count) &&
            !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !title.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}

struct BoltPeerStatus: Decodable {
    let protocolVersion: Int
    let launchReady: Bool
    let actions: [BoltPeerAction]
    let activity: String?
    let extraActions: [BoltPeerDisplayAction]?

    var displayActions: [BoltPeerDisplayAction] {
        actions.map { .init(id: $0.rawValue, title: $0.title) } + (extraActions ?? [])
    }

    enum CodingKeys: String, CodingKey {
        case protocolVersion = "protocol"
        case launchReady = "launch_ready"
        case actions, activity
        case extraActions = "extra_actions"
    }

    static func decode(_ data: Data) throws -> Self {
        let reply = try JSONDecoder().decode(Self.self, from: data)
        guard reply.protocolVersion == 1, reply.actions.count <= 2,
              Set(reply.actions).count == reply.actions.count,
              (reply.extraActions?.count ?? 0) <= 66,
              (reply.extraActions ?? []).allSatisfy({ $0.validExtension }),
              Set(reply.displayActions.map(\.id)).count == reply.displayActions.count else { throw BoltPeerError.badReply }
        return reply
    }

    var canLaunch: Bool { launchReady && (activity == nil || activity == "ready") }

    var connectionSummary: String {
        if canLaunch { return "Connected. Choose an action." }
        switch activity {
        case "game_active":
            return "Connected. A game or launcher is active. Close it, then check again."
        case "activity_unavailable":
            return "Connected, but Windows could not check activity. Actions are blocked. Try checking again."
        default:
            return "Connected, but the PC isn’t ready for actions. Check Windows and try again."
        }
    }
}
