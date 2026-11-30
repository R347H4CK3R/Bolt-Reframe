import Foundation

@main
struct PeerAutoChecks {
    static func main() {
        let scenarios: [(Bool, Bool, Bool, Bool, Bool)] = [
            (true, true, true, true, true),
            (false, true, true, true, false),
            (true, false, true, true, false),
            (true, true, false, true, false),
            (true, true, true, false, false)
        ]
        for (enabled, online, paired, visible, expected) in scenarios {
            precondition(BoltPeerAutoCheck.isAllowed(enabled: enabled, online: online, paired: paired, visible: visible) == expected)
        }
        print("PASS automatic status requires opt-in, Online, pairing, and visible foreground screen")
    }
}
