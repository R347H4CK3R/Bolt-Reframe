import Foundation

/// A main-actor gate for transient snapshots only. Never use this as a history,
/// speech, persistence or tool source. The existing terminal reply is authoritative.
@MainActor
struct BoltRegularDraftGate {
    enum Route: Sendable, Equatable {
        case regularTextNoTools
        case other
    }

    struct Turn: Sendable, Equatable {
        fileprivate let id: UUID
    }

    private var current: Turn?
    private(set) var text: String?

    /// Starting even an ineligible route invalidates prior callbacks.
    mutating func begin(_ route: Route) -> Turn? {
        current = nil
        text = nil
        guard route == .regularTextNoTools else { return nil }
        let turn = Turn(id: UUID())
        current = turn
        return turn
    }

    /// Byte-prefix comparison handles combining marks added by later pieces.
    /// It also blocks duplicates, out-of-order callbacks and rewritten snapshots.
    @discardableResult
    mutating func accept(_ snapshot: String, for turn: Turn) -> Bool {
        guard current == turn, !snapshot.isEmpty,
              snapshot.utf8.count <= 12_000,
              !snapshot.utf8.contains(where: Self.opaqueByte),
              !snapshot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if let text {
            guard snapshot.utf8.count > text.utf8.count, snapshot.utf8.starts(with: text.utf8) else { return false }
        }
        text = snapshot
        return true
    }

    /// Call on cancellation, dismissal, or before publishing a terminal result.
    /// A completion from an obsolete turn must never clear a newer turn.
    @discardableResult
    mutating func retire(_ turn: Turn) -> Bool {
        guard current == turn else { return false }
        current = nil
        text = nil
        return true
    }

    private nonisolated static func opaqueByte(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x7B, 0x5B, 0x60, 0x7E, 0x3C: true // { [ ` ~ <
        default: false
        }
    }
}
