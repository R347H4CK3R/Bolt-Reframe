import Foundation

/// The capability boundary for an explicit regular text-only turn.
/// This type has no access to tools, model metadata, workspace, prior or memory.
enum BoltRegularTextOnlyPolicy {
    static let maximumInputBytes = 850
    static let maximumOutputBytes = 12_000

    private static let system = """
    You are Bolt, running offline on this iPhone. Answer the current question in plain prose.
    You cannot call tools, search, access files, or use saved chat history in this mode.
    Do not emit JSON, tags, code fences, or hidden reasoning. If a request needs those features, explain the limitation.
    """

    static func prompt(for input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= maximumInputBytes else { return nil }
        let safe = text.replacingOccurrences(of: "<|", with: "‹|")
            .replacingOccurrences(of: "\u{0}", with: " ")
        return "<|im_start|>system\n\(system)<|im_end|>\n"
            + "<|im_start|>user\n\(safe)<|im_end|>\n<|im_start|>assistant\n"
    }

    /// Reject a structured or malformed candidate instead of stripping an opener
    /// and leaking its payload. A legitimate structured answer is not supported.
    static func visible(_ candidate: String) -> String? {
        guard !candidate.isEmpty, candidate.utf8.count <= maximumOutputBytes,
              !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        for scalar in candidate.unicodeScalars {
            switch scalar.value {
            case 0x7B, 0x5B, 0x60, 0x7E, 0x3C, 0xFFFD: return nil // { [ ` ~ < replacement
            case 0x0A, 0x09: continue // line feed and tab
            default:
                if CharacterSet.controlCharacters.contains(scalar) { return nil }
            }
        }
        return candidate
    }
}
