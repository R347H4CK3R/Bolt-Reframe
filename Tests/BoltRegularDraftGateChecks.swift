import Foundation

@main
struct BoltRegularDraftGateChecks {
    @MainActor static func main() {
        var gate = BoltRegularDraftGate()
        precondition(gate.begin(.other) == nil)
        let first = gate.begin(.regularTextNoTools)!
        precondition(gate.accept("A", for: first))
        precondition(gate.accept("A\u{301}", for: first))
        precondition(!gate.accept("A", for: first))
        precondition(!gate.accept("A\u{301}", for: first))
        precondition(!gate.accept("Unrelated replacement", for: first))
        for blocked in ["A\u{301}<think>raw", "A\u{301}{raw}", "A\u{301}`raw", String(repeating: "A", count: 12_001)] {
            precondition(!gate.accept(blocked, for: first))
        }
        precondition(gate.text == "A\u{301}")
        precondition(gate.retire(first)) // Stop or finish clears display immediately.
        precondition(gate.text == nil && !gate.accept("late old reply", for: first))
        let second = gate.begin(.regularTextNoTools)!
        precondition(gate.accept("New", for: second))
        precondition(!gate.retire(first))
        precondition(!gate.accept("late old reply", for: first))
        precondition(gate.text == "New")
        precondition(gate.begin(.other) == nil)
        precondition(gate.text == nil && !gate.accept("New old", for: second))
        print("PASS main-actor token, cumulative byte order, no structured draft, and immediate retirement")
    }
}
