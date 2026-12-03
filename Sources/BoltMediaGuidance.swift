import Foundation

// Informational only. This path cannot launch, download, or send anything.
enum BoltMediaGuidance {
    static func reply(to input: String, previousQuestion _: String?) -> String? {
        let normalized = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let current = words(normalized)
        let toolInfo = normalized.replacingOccurrences(of: "‑", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: "?.!"))
        if ["yt-dlp", "ytdlp", "what is yt-dlp", "what about yt-dlp", "explain yt-dlp"].contains(toolInfo) {
            return "yt-dlp is a command-line video downloader for a computer. Bolt on iPhone doesn’t run yt-dlp or download YouTube videos directly. If it’s your own upload, YouTube Studio can save it as an MP4."
        }
        if !current.isDisjoint(with: ["download", "save", "export"]),
           current.contains("youtube"), !current.isDisjoint(with: ["video", "videos", "mp4"]),
           current.isDisjoint(with: ["don't", "never", "prevent", "block", "why"]) {
            return "If it’s your own upload, open YouTube Studio → Content → the video’s ⋮ menu → Download to save an MP4. For someone else’s video, check whether the creator provides a download. Bolt doesn’t fetch YouTube videos or run external command-line tools on this iPhone."
        }
        return nil
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init))
    }
}
