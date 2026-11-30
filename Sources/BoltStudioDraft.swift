import Foundation

enum BoltStudioMode: String, CaseIterable, Identifiable, Sendable {
    case write = "Write", code = "Code", prompt = "Prompts"
    var id: Self { self }

    var system: String {
        switch self {
        case .write:
            "Write a polished draft for the stated audience. For an essay use a title, a clear thesis, supporting paragraphs and a conclusion. Never invent citations. Return the draft, not a promise."
        case .code:
            "Write concise, readable code in the requested language with assumptions and small test cases. Never claim you executed it. Prefer a complete short example over a partial long one."
        case .prompt:
            "Create one copy-ready prompt. Specify objective, inputs, constraints and output format. For images or video, describe subject, framing, lighting and motion where useful. Do not claim generation has happened."
        }
    }
}

struct BoltStudioDraft: Sendable {
    enum InvalidBrief: LocalizedError {
        case empty, tooLong
        var errorDescription: String? {
            self == .empty ? "Describe what you want to make." : "Shorten the brief to 1,200 UTF-8 bytes."
        }
    }

    let mode: BoltStudioMode
    let brief: String
    var system: String { mode.system }
    var prompt: String {
        "<|im_start|>system\n\(system)<|im_end|>\n<|im_start|>user\n\(brief)<|im_end|>\n<|im_start|>assistant\n"
    }

    static func make(_ mode: BoltStudioMode, brief: String) throws -> Self {
        let input = brief.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { throw InvalidBrief.empty }
        guard input.utf8.count <= 1200 else { throw InvalidBrief.tooLong }
        return Self(mode: mode, brief: input.replacingOccurrences(of: "<|", with: "< |")
            .replacingOccurrences(of: "\u{0}", with: " "))
    }
}
