import Foundation

enum BoltLaunchDestination: Equatable {
    case assistant, desk

    static func parse(_ url: URL) -> Self? {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == "boltreframe", c.user == nil, c.password == nil, c.port == nil,
              c.percentEncodedPath.isEmpty, c.query == nil, c.fragment == nil else { return nil }
        switch c.host {
        case "assistant": return .assistant
        case "desk": return .desk
        default: return nil
        }
    }
}
