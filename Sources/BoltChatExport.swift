import Foundation

enum BoltChatExport {
    struct Message: Sendable {
        let isUser: Bool
        let text: String
        let sourceLinks: [String]
    }

    static func plainText(_ messages: [Message]) -> String {
        let blocks = messages.compactMap { message -> String? in
            guard !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let links = message.sourceLinks.filter { link in
                guard let url = URL(string: link), url.scheme == "https", url.host != nil,
                      url.user == nil, url.password == nil else { return false }
                return !link.contains(where: \.isNewline)
            }
            let citations = links.isEmpty ? "" : "\n\nSources:\n" + links.map { "- " + $0 }.joined(separator: "\n")
            return (message.isUser ? "You" : "Bolt") + "\n" + message.text + citations
        }
        return blocks.isEmpty ? "" : "Bolt chat\n\n" + blocks.joined(separator: "\n\n") + "\n"
    }
}
