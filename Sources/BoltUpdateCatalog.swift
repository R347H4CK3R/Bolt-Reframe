import Foundation

enum BoltUpdateCatalog {
    static let bundleIdentifier = "com.nickel.boltreframe"
    static let catalogURL = URL(string: "https://raw.githubusercontent.com/R347H4CK3R/OmniForge/main/unified-source.json")!
    static let instructionsURL = URL(string: "https://github.com/R347H4CK3R/OmniForge/blob/main/catalog/README.md")!
    static let maximumBytes = 262_144

    struct Installed: Sendable {
        let identifier: String
        let version: String
        let build: String

        var canCheck: Bool {
            identifier == BoltUpdateCatalog.bundleIdentifier && Number(version) != nil && Number(build) != nil
        }
    }

    struct Release: Equatable, Sendable {
        let version: String
        let build: String
        let minimumIOS: String
    }

    enum Outcome: Equatable, Sendable {
        case notListed, notNewer, available(Release), requiresNewerIOS(Release)
    }

    enum Failure: LocalizedError {
        case unsupportedInstallation, invalidFeed

        var errorDescription: String? {
            switch self {
            case .unsupportedInstallation: "Bolt cannot identify this installed build. No update request was made."
            case .invalidFeed: "Bolt could not verify the catalog’s version and package metadata."
            }
        }
    }

    private struct Number: Comparable {
        let parts: [UInt32]

        init?(_ raw: String) {
            guard (1...32).contains(raw.utf8.count) else { return nil }
            let segments = raw.split(separator: ".", omittingEmptySubsequences: false)
            guard (1...3).contains(segments.count) else { return nil }
            var values: [UInt32] = []
            for segment in segments {
                guard !segment.isEmpty, segment.utf8.allSatisfy({ (48...57).contains($0) }),
                      let value = UInt32(segment) else { return nil }
                values.append(value)
            }
            parts = values + Array(repeating: 0, count: 3-values.count)
        }

        static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
    }

    private struct Candidate {
        let release: Release
        let version: Number
        let build: Number
        let minimumIOS: Number

        var order: (Number, Number) { (version, build) }
    }

    static func result(in data: Data, installed: Installed, iOS: String) throws -> Outcome {
        guard installed.canCheck, let currentVersion = Number(installed.version),
              let currentBuild = Number(installed.build) else { throw Failure.unsupportedInstallation }
        guard !data.isEmpty, data.count <= maximumBytes, let os = Number(iOS),
              let json = try? JSONSerialization.jsonObject(with: data), let envelope = json as? [String: Any],
              let apps = envelope["apps"] as? [[String: Any]], apps.count <= 128 else { throw Failure.invalidFeed }
        let matching = apps.filter { ($0["bundleIdentifier"] as? String) == bundleIdentifier }
        guard !matching.isEmpty else { return .notListed }
        guard matching.count == 1, let rows = matching[0]["versions"] as? [[String: Any]],
              (1...32).contains(rows.count) else { throw Failure.invalidFeed }
        let candidates = try rows.map { row -> Candidate in
            guard let versionLabel = row["version"] as? String, let version = Number(versionLabel),
                  let buildLabel = row["buildVersion"] as? String, let build = Number(buildLabel),
                  let minimumLabel = row["minOSVersion"] as? String, let minimum = Number(minimumLabel),
                  let bytes = row["size"] as? Int, (4_096...2_147_483_647).contains(bytes),
                  let location = row["downloadURL"] as? String, trustedReleaseAsset(location) else {
                throw Failure.invalidFeed
            }
            return Candidate(release: .init(version: versionLabel, build: buildLabel, minimumIOS: minimumLabel),
                             version: version, build: build, minimumIOS: minimum)
        }
        let newer = candidates.filter { $0.order > (currentVersion, currentBuild) }
        if let compatible = newer.filter({ $0.minimumIOS <= os }).max(by: { $0.order < $1.order }) {
            return .available(compatible.release)
        }
        if let incompatible = newer.max(by: { $0.order < $1.order }) {
            return .requiresNewerIOS(incompatible.release)
        }
        return .notNewer
    }

    private static func trustedReleaseAsset(_ value: String) -> Bool {
        // Metadata only: never return or fetch the archive URL. Known project,
        // releases directory and Bolt-named asset are all necessary.
        guard value.utf8.count <= 350,
              let parsed = URLComponents(string: value), parsed.scheme == "https", parsed.host == "github.com",
              parsed.user == nil, parsed.password == nil, parsed.port == nil, parsed.query == nil, parsed.fragment == nil,
              !parsed.percentEncodedPath.contains("%"), !parsed.percentEncodedPath.contains("//") else { return false }
        let parts = parsed.percentEncodedPath.split(separator: "/")
        guard parts.count == 6, parts[0] == "R347H4CK3R", parts[1] == "Bolt-Reframe",
              parts[2] == "releases", parts[3] == "download" else { return false }
        let tag = String(parts[4]), asset = String(parts[5])
        let component = #"^[A-Za-z0-9][A-Za-z0-9._-]{0,100}$"#
        return !tag.contains("..") && !asset.contains("..")
            && tag.range(of: component, options: .regularExpression) != nil
            && asset.range(of: component, options: .regularExpression) != nil
            && asset.hasPrefix("Bolt-") && asset.hasSuffix(".ipa")
    }
}
