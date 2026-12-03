import Foundation

/// Offline policy for a bundled, human-reviewed catalog. Never load an unsigned remote catalog here.
/// This does not acquire a URL or hash a file. The transport must stream-hash the actual staged file,
/// enforce a pinned HTTPS redirect policy, then hand that same verified stage to atomic import.
enum BoltModelCatalogPolicy {
    static let minimumBytes: Int64 = 1_048_576
    static let maximumBytes: Int64 = 2_700_000_000
    static let importReserveBytes: Int64 = 128 * 1024 * 1024

    enum PolicyError: Error, Equatable {
        case invalidCatalog, invalidMetadata, duplicateID, consentRequired
        case insufficientStorage, insufficientMemory, sizeMismatch, shaMismatch, unsupportedGGUF
    }
    enum Family: String, Decodable, Sendable {
        case smollm2, mistral, qwen2_5, qwen3
    }
    enum Quantization: String, Decodable, Sendable {
        case q4_0 = "Q4_0", q4KM = "Q4_K_M", q5KM = "Q5_K_M", q8_0 = "Q8_0"
    }
    enum ModelLicense: String, Decodable, Sendable {
        case apache2 = "Apache-2.0", mit = "MIT"
    }

    // The sole reviewed legacy header repack. Source/packed tuples match the pinned
    // ModelPack/packing-plan.json, but are not obtained from a runtime manifest.
    enum ReviewedQwen3 {
        static let revision = "18727206c51467496bfba014368bd0a30e97f411"
        static let stockBytes: Int64 = 2_497_281_120
        static let stockSHA = "3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597"
        static let packedBytes: Int64 = 2_497_282_720
        static let packedSHA = "430e67300a501e31fa0a1a7d458d271c119c20ff2f35e92428619b72d2b6f018"

        // Separate Qwen first-party LICENSE, reviewed for this specific stock quantization.
        // Unsloth's exact GGUF pointer identifies the Qwen3-4B-Instruct-2507 derivative and
        // declares Apache-2.0. This notice is display evidence, not a model download origin.
        struct NoticeEvidence: Sendable {
            let publisher: String
            let repository: String
            let revision: String
            let license: ModelLicense

            var url: String {
                "https://huggingface.co/\(publisher)/\(repository)/blob/\(revision)/LICENSE"
            }
        }
        static let notice = NoticeEvidence(publisher: "Qwen", repository: "Qwen3-4B-Instruct-2507",
            revision: "1b4199c4f36b0cef378bfb12390c18780c18af4c", license: .apache2)

        static func matchesSource(_ entry: Entry) -> Bool {
            entry.publisher == "unsloth"
                && entry.repository == "Qwen3-4B-Instruct-2507-GGUF"
                && entry.filename == "Qwen3-4B-Instruct-2507-Q4_K_M.gguf"
                && entry.revision == revision && entry.byteCount == stockBytes && entry.sha256 == stockSHA
                && entry.family == .qwen3 && entry.quantization == .q4KM && entry.license == notice.license
        }
    }

    struct Entry: Decodable, Identifiable, Sendable {
        let id: String
        let title: String
        let summary: String
        let family: Family
        let quantization: Quantization
        let license: ModelLicense
        let revision: String
        let publisher: String
        let repository: String
        let filename: String
        let sha256: String
        let byteCount: Int64
        let estimatedMemoryBytes: Int64
        let contextTokens: Int
        let downloadURL: URL
        let licenseURL: URL

        private enum Keys: String, CaseIterable, CodingKey {
            case id, title, summary, family, quantization, license, revision, publisher, repository
            case filename, sha256, byteCount, estimatedMemoryBytes, contextTokens, downloadURL, licenseURL
        }
        private struct AnyKey: CodingKey {
            var stringValue: String
            init?(stringValue: String) { self.stringValue = stringValue }
            var intValue: Int? { nil }
            init?(intValue: Int) { return nil }
        }

        init(from decoder: Decoder) throws {
            let raw = try decoder.container(keyedBy: AnyKey.self)
            guard Set(raw.allKeys.map(\.stringValue)) == Set(Keys.allCases.map(\.rawValue)) else {
                throw PolicyError.invalidMetadata
            }
            let c = try decoder.container(keyedBy: Keys.self)
            id = try c.decode(String.self, forKey: .id)
            title = try c.decode(String.self, forKey: .title)
            summary = try c.decode(String.self, forKey: .summary)
            family = try c.decode(Family.self, forKey: .family)
            quantization = try c.decode(Quantization.self, forKey: .quantization)
            license = try c.decode(ModelLicense.self, forKey: .license)
            revision = try c.decode(String.self, forKey: .revision)
            publisher = try c.decode(String.self, forKey: .publisher)
            repository = try c.decode(String.self, forKey: .repository)
            filename = try c.decode(String.self, forKey: .filename)
            sha256 = try c.decode(String.self, forKey: .sha256)
            byteCount = try c.decode(Int64.self, forKey: .byteCount)
            estimatedMemoryBytes = try c.decode(Int64.self, forKey: .estimatedMemoryBytes)
            contextTokens = try c.decode(Int.self, forKey: .contextTokens)
            let rawDownload = try c.decode(String.self, forKey: .downloadURL)
            let rawLicense = try c.decode(String.self, forKey: .licenseURL)
            // Swift initialization cannot call instance methods until every stored field is set.
            guard let source = URL(string: rawDownload), let notice = URL(string: rawLicense) else {
                throw PolicyError.invalidMetadata
            }
            downloadURL = source
            licenseURL = notice
            let origin = "https://huggingface.co/\(publisher)/\(repository)"
            guard Self.identifier(id, limit: 64),
                  Self.identifier(publisher, limit: 96), Self.identifier(repository, limit: 128),
                  filename.hasSuffix(".gguf"), Self.identifier(String(filename.dropLast(5)), limit: 160),
                  Self.plain(title, limit: 120), Self.plain(summary, limit: 512),
                  Self.hexadecimal(revision, count: 40), Self.hexadecimal(sha256, count: 64),
                  (BoltModelCatalogPolicy.minimumBytes...BoltModelCatalogPolicy.maximumBytes).contains(byteCount),
                  estimatedMemoryBytes >= byteCount, estimatedMemoryBytes <= 16_000_000_000,
                  (512...32_768).contains(contextTokens),
                  rawDownload == "\(origin)/resolve/\(revision)/\(filename)" else {
                throw PolicyError.invalidMetadata
            }
            let expectedNotice = ReviewedQwen3.matchesSource(self)
                ? ReviewedQwen3.notice.url : "\(origin)/blob/\(revision)/LICENSE"
            guard rawLicense == expectedNotice else {
                throw PolicyError.invalidMetadata
            }
        }

        /// Only populate the corresponding approval parameter after displaying this exact
        /// artifact and receiving explicit user consent for its network download.
        var consentIdentity: String {
            [id, title, summary, family.rawValue, quantization.rawValue, revision, sha256,
             String(byteCount), String(estimatedMemoryBytes), String(contextTokens),
             license.rawValue, downloadURL.absoluteString, licenseURL.absoluteString].joined(separator: "\u{0}")
        }

        func matches(_ query: String) -> Bool {
            let text = [id, title, summary, family.rawValue, quantization.rawValue, license.rawValue].joined(separator: " ")
            return query.split(whereSeparator: { $0.isWhitespace }).allSatisfy {
                text.localizedCaseInsensitiveContains(String($0))
            }
        }

        private static func identifier(_ value: String, limit: Int) -> Bool {
            func letterOrDigit(_ b: UInt8) -> Bool {
                (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b)
            }
            let bytes = value.utf8
            guard bytes.count <= limit, let first = bytes.first, let last = bytes.last,
                  letterOrDigit(first), letterOrDigit(last) else { return false }
            return bytes.allSatisfy { letterOrDigit($0) || $0 == 45 || $0 == 46 || $0 == 95 }
        }

        private static func plain(_ value: String, limit: Int) -> Bool {
            !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.utf8.count <= limit
                && !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        }

        fileprivate static func hexadecimal(_ value: String, count: Int) -> Bool {
            value.utf8.count == count && value.utf8.contains(where: { $0 != 48 })
                && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
    }

    struct Capacity: Sendable {
        let freeStorageBytes: Int64
        let availableMemoryBytes: Int64
    }

    struct Permit: Sendable {
        fileprivate let entry: Entry
        fileprivate init(_ entry: Entry) { self.entry = entry }
        var url: URL { entry.downloadURL }
        var expectedBytes: Int64 { entry.byteCount }
    }

    static func loadReviewedCatalog(_ data: Data) throws -> [Entry] {
        guard data.count <= 262_144 else { throw PolicyError.invalidCatalog }
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        guard entries.count <= 128 else { throw PolicyError.invalidCatalog }
        var ids = Set<String>()
        for entry in entries {
            guard ids.insert(entry.id.lowercased()).inserted else { throw PolicyError.duplicateID }
        }
        return entries
    }

    static func authorize(_ entry: Entry, approved: String?, capacity: Capacity) throws -> Permit {
        guard approved == entry.consentIdentity else { throw PolicyError.consentRequired }
        // A download and its importer’s exclusive temporary copy may coexist.
        let storage = 2 * entry.byteCount + importReserveBytes
        guard capacity.freeStorageBytes >= storage else { throw PolicyError.insufficientStorage }
        guard capacity.availableMemoryBytes >= entry.estimatedMemoryBytes else { throw PolicyError.insufficientMemory }
        return Permit(entry)
    }

    static func verify(_ permit: Permit, measuredBytes: Int64, measuredSHA256: String, header: Data) throws {
        guard measuredBytes == permit.entry.byteCount else { throw PolicyError.sizeMismatch }
        guard Entry.hexadecimal(measuredSHA256, count: 64), measuredSHA256 == permit.entry.sha256 else {
            throw PolicyError.shaMismatch
        }
        let prefix = Array(header.prefix(8))
        guard prefix.count == 8, prefix[0...3].elementsEqual([71, 71, 85, 70]),
              prefix[4] == 2 || prefix[4] == 3, prefix[5...7].allSatisfy({ $0 == 0 }) else {
            throw PolicyError.unsupportedGGUF
        }
    }
}
