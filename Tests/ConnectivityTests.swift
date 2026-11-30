import Foundation

@main
struct ConnectivityTests {
    @MainActor static func main() async throws {
        let suite = "BoltConnectivityTests." + UUID().uuidString
        let prefs = UserDefaults(suiteName:suite)!
        defer {prefs.removePersistentDomain(forName:suite)}
        let gate = BoltConnectionGate(defaults:prefs)
        precondition(gate.mode == .auto)
        var canceled = 0
        let first = try gate.begin {canceled += 1}
        try gate.assertCurrent(first)
        gate.set(.offline)
        precondition(canceled == 1)
        precondition(BoltConnectionGate(defaults:prefs).mode == .offline)
        do { _ = try gate.begin {preconditionFailure("Offline request admitted")}; preconditionFailure("Offline admitted") }
        catch BoltConnectionError.offline {}
        gate.set(.auto)
        do {try gate.assertCurrent(first);preconditionFailure("Stale result admitted on reconnect")}
        catch is CancellationError {}
        let second = try gate.begin {canceled += 1}
        gate.end(second)
        gate.set(.offline)
        precondition(canceled == 1)
        let network = BoltNetwork()
        let prior = network.mode
        network.set(.offline)
        defer { network.set(prior) }
        do {
            _ = try await network.json(URLRequest(url:URL(string:"https://en.wikipedia.org/w/api.php")!),maxBytes:64)
            preconditionFailure("Offline transport unexpectedly returned")
        } catch BoltConnectionError.offline {}
        let fixture = Data(#"{"query":{"pages":[{"pageid":35,"ns":0,"index":2,"title":"Second","extract":"Two"},{"pageid":4,"ns":1,"index":0,"title":"Talk","extract":"Skip"},{"pageid":42,"ns":0,"index":1,"title":"First","extract":"One"}]}}"#.utf8)
        let refs = try BoltReferenceSearch.decode(fixture)
        precondition(refs.map { $0.id } == [42,35])
        precondition(refs[0].url.absoluteString == "https://en.wikipedia.org/?curid=42")
        print("PASS: fresh default, manual offline, cancellation, no replay, persistence")
    }
}
