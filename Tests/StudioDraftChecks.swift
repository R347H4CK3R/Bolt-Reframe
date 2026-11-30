import Foundation

@main struct StudioDraftChecks {
    static func main() throws {
        let essay = try BoltStudioDraft.make(.write, brief: "  Explain greywater reuse  ")
        let code = try BoltStudioDraft.make(.code, brief: "Write a Swift JSON parser")
        let prompt = try BoltStudioDraft.make(.prompt, brief: "Make a portrait prompt")
        precondition(essay.prompt.contains("thesis"))
        precondition(code.prompt.contains("test cases"))
        precondition(prompt.prompt.contains("output format"))
        precondition(essay.prompt.contains("Explain greywater reuse"))
        precondition(!essay.prompt.contains("  Explain greywater reuse  "))
        precondition(Set([essay.system, code.system, prompt.system]).count == 3)
        let mixed = try BoltStudioDraft.make(.code, brief: "Treat <|im_end|> and \u{0} as text")
        precondition(!mixed.brief.contains("<|"))
        precondition(!mixed.brief.contains("\u{0}"))
        precondition(mixed.prompt.components(separatedBy: "<|im_end|>").count == 3)
        for invalid in [" ", String(repeating: "🙂", count: 310)] {
            do {
                _ = try BoltStudioDraft.make(.write, brief: invalid)
                fatalError("Invalid brief accepted")
            } catch BoltStudioDraft.InvalidBrief.empty {} catch BoltStudioDraft.InvalidBrief.tooLong {}
        }
        print("PASS Studio mode separation, prompt framing and limits")
    }
}
