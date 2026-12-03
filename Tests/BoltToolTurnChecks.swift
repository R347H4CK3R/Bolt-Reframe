import Foundation
@main struct BoltToolTurnChecks {
    static func main() {
        func check(_ pass: Bool, _ why: String) { if !pass { print("FAIL: \(why)"); exit(1) } }
        let same = ToolCall(tool:"lookup",args:["subject":"Grace","count":"2"])
        let reordered = ToolCall(tool:"lookup",args:["count":"2","subject":"Grace"])
        let different = ToolCall(tool:"lookup",args:["subject":"Grace","count":"3"])
        var turn=BoltToolTurn()
        check(turn.claim(same), "first tool allowed")
        check(!turn.claim(reordered), "reordered duplicate blocked")
        check(turn.claim(different), "new arguments allowed")
        check(!turn.claim(same), "repeat still blocked")
        var another=BoltToolTurn()
        check(another.claim(same), "new turn gets its own budget")
        print("PASS: identical requests cannot re-run in one turn; distinct requests and fresh turns remain allowed.")
    }
}
