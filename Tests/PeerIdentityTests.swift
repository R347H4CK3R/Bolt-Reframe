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
        print("PASS: exact tailnet DNS target and fixed action/status paths")
    }
}
