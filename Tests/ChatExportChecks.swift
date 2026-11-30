import Foundation

@main
struct ChatExportChecks {
    static func main() {
        precondition(BoltChatExport.plainText([]).isEmpty, "No phantom transcript")
        let messages = [
            BoltChatExport.Message(isUser: true, text: "Where is my café?\nSecond line", sourceLinks: []),
            BoltChatExport.Message(isUser: false, text: "It's nearby.", sourceLinks: ["https://example.com/public"]),
            BoltChatExport.Message(isUser: true, text: "", sourceLinks: [])
        ]
        let text = BoltChatExport.plainText(messages)
        precondition(text == "Bolt chat\n\nYou\nWhere is my café?\nSecond line\n\nBolt\nIt's nearby.\n\nSources:\n- https://example.com/public\n")
        precondition(String(data: Data(text.utf8), encoding: .utf8) == text)
        print("PASS chat export order, multiline UTF-8, references and empty transcript")
    }
}
