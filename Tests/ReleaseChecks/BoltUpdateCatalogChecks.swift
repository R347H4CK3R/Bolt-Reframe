import Foundation

@main struct BoltUpdateCatalogChecks {
    static let publicURL = "https://github.com/R347H4CK3R/Bolt-Reframe/releases/download/v3/Bolt-3.0.0.ipa"

    static func item(_ version: String, _ build: String, minimum: String = "18.0", url: String = publicURL) -> [String: Any] {
        ["version": version, "buildVersion": build, "minOSVersion": minimum, "downloadURL": url, "size": 123456]
    }
    static func app(_ id: String, _ rows: [[String: Any]]) -> [String: Any] {
        ["bundleIdentifier": id, "name": "Bolt", "versions": rows]
    }
    static func feed(_ apps: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["apps": apps], options: [.sortedKeys])
    }
    static func check(_ apps: [[String: Any]], installed: BoltUpdateCatalog.Installed, ios: String = "27.2.1") throws -> BoltUpdateCatalog.Outcome {
        try BoltUpdateCatalog.result(in: feed(apps), installed: installed, iOS: ios)
    }
    static func mustReject(_ data: Data, installed: BoltUpdateCatalog.Installed) throws {
        do {
            _ = try BoltUpdateCatalog.result(in: data, installed: installed, iOS: "27.2.1")
            fatalError("Malformed or unapproved feed passed")
        } catch BoltUpdateCatalog.Failure.invalidFeed {}
    }
    static func main() throws {
        let id = "com.nickel.boltreframe"
        let installed = BoltUpdateCatalog.Installed(identifier: id, version: "3.0.0", build: "19")
        let legacy = app("com.nickel.offlineaipet", [item("99.0.0", "999")])
        precondition(BoltUpdateCatalog.catalogURL.absoluteString == "https://raw.githubusercontent.com/R347H4CK3R/OmniForge/main/unified-source.json")
        let notListed = try check([legacy], installed: installed)
        precondition(notListed == .notListed)

        let next = try check([legacy, app(id, [item("2.99.0","999"), item("3.0","019"), item("3.0.0", "20"), item("3.0.0","18")])], installed: installed)
        precondition(next == .available(.init(version: "3.0.0", build: "20", minimumIOS: "18.0")))
        let newerTrain = try check([app(id, [item("3.0.10","1"), item("3.0.9","999")])], installed: installed)
        precondition(newerTrain == .available(.init(version: "3.0.10", build: "1", minimumIOS: "18.0")))
        let current = try check([app(id, [item("3.0","19"), item("2.0.1","999")])], installed: installed)
        precondition(current == .notNewer)
        let requiresIOS = try check([app(id, [item("3.1.0","20", minimum: "29.0")])], installed: installed)
        precondition(requiresIOS == .requiresNewerIOS(.init(version: "3.1.0", build: "20", minimumIOS: "29.0")))
        let compatible = try check([app(id, [item("3.1.0","20", minimum: "29.0"), item("3.0.1","20")])], installed: installed)
        precondition(compatible == .available(.init(version: "3.0.1", build: "20", minimumIOS: "18.0")))

        try mustReject(Data("not json".utf8), installed: installed)
        try mustReject(Data(repeating: 32, count: BoltUpdateCatalog.maximumBytes + 1), installed: installed)
        try mustReject(try feed([app(id,[item("3.1.0","20")]),app(id,[item("3.1.1","21")])]), installed: installed)
        for row in [item("3.1.0-beta","20"), item("3.1.0","-1"), item("3.1.0","20", minimum: "27.x"),
                    item("3.1.0","20",url: "https://github.com/R347H4CK3R/OmniForge/releases/download/v99/Bolt-3.0.0.ipa"),
                    item("3.1.0","20",url: "https://github.com/R347H4CK3R/Bolt-Reframe/releases/download/v3/AIPet-unsigned.ipa"),
                    item("3.1.0","20",url: "https://github.com/R347H4CK3R/Bolt-Reframe/releases/download/v3/Bolt-3.0.0.ipa?redirect=elsewhere"),
                    item("3.1.0","20",url: "https://github.com/R347H4CK3R/Bolt-Reframe/releases/download/v3%2Felse/Bolt-3.0.0.ipa")] {
            try mustReject(try feed([app(id,[row])]), installed: installed)
        }
        let different = BoltUpdateCatalog.Installed(identifier: "com.nickel.offlineaipet", version: "0.8.0", build: "8")
        precondition(!different.canCheck)
        do {
            _ = try BoltUpdateCatalog.result(in: feed([legacy]), installed: different, iOS: "27.2.1")
            fatalError("Legacy runtime was allowed to claim current Bolt")
        } catch BoltUpdateCatalog.Failure.unsupportedInstallation {}

        if CommandLine.arguments.count == 2 {
            let currentCatalog = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
            let actual = try BoltUpdateCatalog.result(in: currentCatalog, installed: installed, iOS: "27.2.1")
            precondition(actual == .notListed, "Expected the independently checked live legacy-only catalog identity")
            print("PASS actual live catalog has no current Bolt entry; legacy same-name app not offered")
        }
        print("PASS exact identity, numeric version/build, min iOS, malformed/oversize, unrelated URL and legacy exclusion")
    }
}
