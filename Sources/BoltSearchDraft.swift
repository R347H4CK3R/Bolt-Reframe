import Foundation

enum BoltSearchDraft {
    static func recover(question: String, existingDraft: String) -> String? {
        let cleaned = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, existingDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return cleaned
    }
}
