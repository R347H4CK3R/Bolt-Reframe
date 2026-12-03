import Foundation

// Answers the app-state question. It cannot toggle connectivity or fetch anything.
enum BoltModeGuidance {
    static func reply(_ input: String, mode: BoltConnectionMode) -> String? {
        let query = input.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        let requests: Set<String> = [
            "what mode are you in", "what mode am i in", "what mode is bolt in", "which mode are you in",
            "are you in offline mode", "are you in auto mode", "are you offline", "are you online",
            "switch to auto", "switch to offline", "go online", "go offline",
            "how do i switch to auto", "how do i switch to offline",
            "can t get out of offline mode", "cannot get out of offline mode",
            "how do i exit offline mode", "how do i leave offline mode",
            "stuck in offline mode", "i m stuck in offline mode",
            "offline mode won t turn off", "offline mode will not turn off",
            "turn off offline mode", "get me out of offline mode", "how do i turn offline mode off",
            "turn auto back on", "where s the auto button"
        ]
        let words = Set(query.split(separator: " ").map(String.init))
        let comparesModes = words.isSuperset(of: ["offline","auto","mode"])
            && words.count <= 9 && !words.isDisjoint(with: ["am","are","which","what"])
        guard requests.contains(query) || comparesModes else { return nil }
        if mode == .auto {
            return "You are in Auto mode. Your normal chat stays on this iPhone. Tap Search Wikipedia to use the web, or ask for a public GitHub release. Tap Offline above the message box to turn internet requests off."
        }
        return "You are in Offline mode. Bolt won’t make internet requests. Tap Auto above the message box to turn on web lookups when you ask for them."
    }
}
