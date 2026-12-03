import Foundation

/// Transient draft display only. On completion the caller still classifies and
/// commits the authoritative model reply; snapshots are not history or voice.
struct BoltStreamingDraft {
    private enum State: Equatable { case undecided, text, sealed }
    static let maximumBytes = 12_000

    private let limit: Int
    private var bytes = Data()
    private var state: State = .undecided
    private var lastPublishedByteCount = 0

    init(limit: Int = BoltStreamingDraft.maximumBytes) {
        self.limit = min(max(limit, 1), Self.maximumBytes)
    }

    /// Multiple appends coalesce; the consumer controls snapshot cadence.
    mutating func append(_ chunk: Data) {
        guard state != .sealed else { return }
        guard chunk.count <= limit - bytes.count else { seal(); return }
        bytes.append(chunk)
    }

    /// One newest cumulative snapshot, not deltas. No output on unchanged polls,
    /// a split scalar, a conservative structured prefix, or a sealed turn.
    mutating func takeSnapshot() -> String? {
        guard state != .sealed, bytes.count > lastPublishedByteCount else { return nil }
        let text: String
        let validCount: Int
        if let whole = String(data: bytes, encoding: .utf8) {
            text = whole
            validCount = bytes.count
        } else {
            var partial: (String, Int)?
            for tailCount in 1...min(3, bytes.count) {
                let tail = Array(bytes.suffix(tailCount))
                guard Self.isIncompleteScalar(tail) else { continue }
                let prefix = Data(bytes.dropLast(tailCount))
                if let decoded = String(data: prefix, encoding: .utf8) {
                    partial = (decoded, prefix.count)
                    break
                }
            }
            guard let partial else { seal(); return nil }
            text = partial.0
            validCount = partial.1
        }
        guard validCount > lastPublishedByteCount else { return nil }

        if state == .undecided {
            let leading = text.unicodeScalars.first { scalar in
                !CharacterSet.whitespacesAndNewlines.contains(scalar)
                    && !CharacterSet.controlCharacters.contains(scalar) && scalar.value != 0xFEFF
            }
            guard leading != nil else { return nil }
            state = .text
        }
        // Treat tags, JSON and fences as opaque anywhere in the decoded prefix,
        // not just at its first visible character. Stop previewing before any
        // opener is exposed, including a tag split across llama pieces.
        if text.unicodeScalars.contains(where: { Self.isStructuredOpener($0.value) }) {
            seal()
            return nil
        }
        lastPublishedByteCount = validCount
        return text
    }

    /// Cancel or finish the display stream; late chunks are ignored.
    mutating func seal() {
        state = .sealed
        bytes.removeAll(keepingCapacity: false)
    }

    private static func isStructuredOpener(_ value: UInt32) -> Bool {
        switch value {
        case 0x7B, 0x5B, 0x60, 0x7E, 0x3C: true // { [ ` ~ <
        default: false
        }
    }

    private static func isIncompleteScalar(_ tail: [UInt8]) -> Bool {
        guard let first = tail.first else { return false }
        let length: Int
        switch first {
        case 0xC2...0xDF: length = 2
        case 0xE0...0xEF: length = 3
        case 0xF0...0xF4: length = 4
        default: return false
        }
        guard tail.count < length,
              tail.dropFirst().allSatisfy({ (0x80...0xBF).contains($0) }) else { return false }
        if tail.count > 1 {
            switch first {
            case 0xE0: return tail[1] >= 0xA0
            case 0xED: return tail[1] <= 0x9F
            case 0xF0: return tail[1] >= 0x90
            case 0xF4: return tail[1] <= 0x8F
            default: break
            }
        }
        return true
    }
}
