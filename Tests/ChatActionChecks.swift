import Foundation

@main struct ChatActionChecks {
    static func main() {
        precondition(BoltChatAction.match("Find a way to generate images") == .imageStudio)
        precondition(BoltChatAction.match("Why can't you download the tools required") == .toolFinder)
        precondition(BoltChatAction.match("Generate text for an image prompt") == nil)
        precondition(BoltChatAction.match("Find photos in my notes") == nil)
        print("PASS screenshot requests route to actual in-app actions")
    }
}
