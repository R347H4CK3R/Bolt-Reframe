import Foundation

@main
struct BoltStreamingDraftChecks {
    static func main() {
        var stream = BoltStreamingDraft()
        precondition(stream.takeSnapshot() == nil)
        stream.append(Data([0x41, 0xC3]))
        precondition(stream.takeSnapshot() == "A")
        precondition(stream.takeSnapshot() == nil)
        stream.append(Data([0xA9]))
        stream.append(Data("B".utf8))
        precondition(stream.takeSnapshot() == "AéB")
        precondition(stream.takeSnapshot() == nil)

        let apple = Array("🍎".utf8)
        for split in 1..<apple.count {
            var emoji = BoltStreamingDraft()
            emoji.append(Data(apple.prefix(split)))
            precondition(emoji.takeSnapshot() == nil)
            emoji.append(Data(apple.dropFirst(split)))
            precondition(emoji.takeSnapshot() == "🍎")
        }

        for sample in ["{\"tool\":\"calculate\"}", "[{\"tool\":1}]", "```json\n{}", "~~~swift", "<think>private"] {
            var hidden = BoltStreamingDraft()
            hidden.append(Data([0xE3, 0x80])) // split leading U+3000 Ideographic Space
            precondition(hidden.takeSnapshot() == nil)
            hidden.append(Data([0x80]))
            precondition(hidden.takeSnapshot() == nil)
            for byte in sample.utf8 {
                hidden.append(Data([byte]))
                precondition(hidden.takeSnapshot() == nil)
            }
        }

        for opener in ["{", "[", "`", "~", "<"] {
            var hiddenSuffix = BoltStreamingDraft()
            hiddenSuffix.append(Data("Safe prefix ".utf8))
            precondition(hiddenSuffix.takeSnapshot() == "Safe prefix ")
            hiddenSuffix.append(Data(opener.utf8))
            precondition(hiddenSuffix.takeSnapshot() == nil)
            hiddenSuffix.append(Data("never preview this".utf8))
            precondition(hiddenSuffix.takeSnapshot() == nil)
        }

        var malformed = BoltStreamingDraft()
        malformed.append(Data([0x41, 0xF0, 0x80]))
        precondition(malformed.takeSnapshot() == nil)
        malformed.append(Data("B".utf8))
        precondition(malformed.takeSnapshot() == nil)

        var limited = BoltStreamingDraft(limit: 2)
        limited.append(Data("AB".utf8))
        precondition(limited.takeSnapshot() == "AB")
        limited.append(Data("C".utf8))
        precondition(limited.takeSnapshot() == nil)
        limited.append(Data("D".utf8))
        precondition(limited.takeSnapshot() == nil)

        stream.seal()
        stream.append(Data("late".utf8))
        precondition(stream.takeSnapshot() == nil)
        print("PASS split UTF-8, coalesced bounded drafts, structured suppression, and cancellation seal")
    }
}
