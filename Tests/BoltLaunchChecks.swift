import Foundation

@main enum BoltLaunchChecks {
    static func main() {
        precondition(BoltLaunchDestination.parse(URL(string: "boltreframe://desk")!) == .desk)
        precondition(BoltLaunchDestination.parse(URL(string: "boltreframe://assistant")!) == .assistant)
        for text in ["boltreframe://desk?text=private", "boltreframe://desk#prompt",
                     "boltreframe://desk/run", "boltreframe://user@desk",
                     "boltreframe://desk:18", "https://desk", "boltreframe://memory"] {
            precondition(BoltLaunchDestination.parse(URL(string: text)!) == nil)
        }
        print("Bolt launch shortcuts navigate only, with no attached text or execution")
    }
}
