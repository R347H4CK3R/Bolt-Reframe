import Foundation

@main
struct PeerIdentityTests {
    static func main() throws {
        let key = String(repeating:"a",count:64)
        let pair = try BoltPeerIdentity(host:"desktop.example.ts.net", key:key)
        precondition(pair.url(for:.status)?.absoluteString == "https://desktop.example.ts.net/v1/status")
        precondition(pair.url(for:.actions)?.absoluteString == "https://desktop.example.ts.net/v1/actions")
        for value in ["evil.ts.net.evil.com","https://desktop.example.ts.net","desktop.example.ts.net@evil.net","123.4.5.6","a.b.ts.net/path","a.b.ts.net:53",".ts.net","example.ts.net","a.-b.ts.net"] {
            do { _ = try BoltPeerIdentity(host:value,key:key); preconditionFailure("Accepted unsafe peer value") }
            catch BoltPeerError.badPair {}
        }
        do { _ = try BoltPeerIdentity(host:"desktop.example.ts.net",key:"abc"); preconditionFailure("Accepted weak key") }
        catch BoltPeerError.badPair {}
        func status(_ ready: Bool, _ activity: String?) throws -> BoltPeerStatus {
            var body: [String: Any] = ["protocol": 1, "actions": ["open_notepad"], "launch_ready": ready]
            if let activity { body["activity"] = activity }
            return try BoltPeerStatus.decode(JSONSerialization.data(withJSONObject: body))
        }
        let ready = try status(true, "ready")
        precondition(ready.canLaunch && ready.connectionSummary.contains("Choose an action"))
        let gaming = try status(false, "game_active")
        precondition(!gaming.canLaunch && gaming.connectionSummary.contains("game or launcher"))
        let unavailable = try status(false, "activity_unavailable")
        precondition(!unavailable.canLaunch && unavailable.connectionSummary.contains("could not check activity"))
        let legacy = try status(false, nil)
        precondition(!legacy.canLaunch && !legacy.connectionSummary.contains("game"))
        let blocked = try status(false, "ready")
        let contradictory = try status(true, "game_active")
        let unknown = try status(true, "new_status")
        let oldReady = try status(true, nil)
        precondition(!blocked.canLaunch && !contradictory.canLaunch && !unknown.canLaunch && oldReady.canLaunch)
        let extensionReply: [String: Any] = [
            "protocol": 1, "actions": ["open_notepad"], "launch_ready": true,
            "extra_actions": [["id": "paint", "title": "Paint"],
                              ["id": "local_example", "title": "Example App"]]]
        let actions = try BoltPeerStatus.decode(JSONSerialization.data(withJSONObject: extensionReply)).displayActions
        precondition(actions.map(\.id) == ["open_notepad", "paint", "local_example"])
        for bad in ["open_notepad", "cmd.exe", "local_../path"] {
            var invalid = extensionReply
            invalid["extra_actions"] = [["id": bad, "title": "No"]]
            do {
                _ = try BoltPeerStatus.decode(JSONSerialization.data(withJSONObject: invalid))
                preconditionFailure("Accepted an unrecognized action")
            } catch BoltPeerError.badReply {}
        }
        print("PASS: status distinguishes the two blocked states and falls back safely")
        print("PASS: exact tailnet DNS target and fixed action/status paths")
    }
}
