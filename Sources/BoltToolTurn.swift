import Foundation
/// Scope the seen calls to one answer. Every distinct validated request still
/// uses the existing execution budget; repeating the same arguments can't rerun.
struct BoltToolTurn {
    private var seen: [ToolCall] = []
    mutating func claim(_ request: ToolCall) -> Bool {
        guard !seen.contains(request) else { return false }
        seen.append(request)
        return true
    }
}
