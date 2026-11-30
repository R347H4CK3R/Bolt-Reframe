import Foundation

enum BoltChatAction: String, Identifiable, Sendable {
    case imageStudio, toolFinder
    var id: String { rawValue }

    static func match(_ input: String) -> Self? {
        let words = Set(input.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let imageWords: Set<String> = ["image", "images", "artwork", "picture", "pictures", "poster", "illustration"]
        let createWords: Set<String> = ["generate", "create", "draw", "make", "render", "design"]
        if !words.isDisjoint(with: imageWords), !words.isDisjoint(with: createWords),
           words.isDisjoint(with: ["text", "code", "website", "diagram", "calculate"]) { return .imageStudio }
        if !words.isDisjoint(with: ["tools", "tool", "plugins", "plugin"]),
           !words.isDisjoint(with: ["download", "find", "locate", "install"]) { return .toolFinder }
        return nil
    }

    var title: String { self == .imageStudio ? "Open Image Studio" : "Open Tool Finder" }
    var icon: String { self == .imageStudio ? "photo.badge.plus" : "wrench.and.screwdriver" }
    var reply: String {
        switch self {
        case .imageStudio:
            "Image Studio can make and export stylized landscapes, space scenes, abstract artwork, and robots right on your iPhone. It does not create photorealistic images."
        case .toolFinder:
            "I can locate built-in tools and open compatible recipes. Tool Finder shows what’s available. Separate apps need to be installed through iOS."
        }
    }
}
