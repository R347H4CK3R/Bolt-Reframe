import Foundation

struct LearningReport: Decodable, Sendable {
    enum Invalid: LocalizedError {
        case receipt
        var errorDescription: String? {
            "This isn’t a complete Bolt learning report from the supported benchmark."
        }
    }

    struct Delta: Decodable, Sendable {
        let status: String
        let improved: [String]
        let regressed: [String]
        let before: Int?
        let after: Int?
        let cases: Int?
        enum CodingKeys: String, CodingKey {
            case status, improved, regressed, cases
            case before = "before_passed"
            case after = "after_passed"
        }
    }

    let dataFingerprint: String
    let benchmark: String?
    let approved: Int
    let examples: Int
    let steps: Int
    let peak: Int
    let probe: Bool
    let delta: Delta?

    enum CodingKeys: String, CodingKey {
        case dataFingerprint = "approved_sha256"
        case benchmark = "benchmark_sha256"
        case approved = "approved_examples"
        case examples = "training_examples"
        case steps = "completed_steps"
        case peak = "peak_reserved_mib"
        case probe
        case delta = "learning"
    }

    static let benchmarkFingerprint = "8dbabae1bca4e32e9630ef02aef25a036698ea57cb9ccadf79019fc4f202c95a"
    static let titles: [String:String] = [
        "project-search": "Picked the local search tool",
        "exact-diff": "Proposed an exact edit without writing",
        "plan-first": "Asked before overwriting a file",
        "verification": "Distinguished a build from an iPhone test",
        "tool-recipe": "Chose a read-only tool sequence"
    ]

    static func validated(_ bytes: Data) throws -> LearningReport {
        guard !bytes.isEmpty, bytes.count <= 16_384,
              let report = try? JSONDecoder().decode(Self.self, from: bytes),
              report.dataFingerprint.utf8.count == 64,
              report.dataFingerprint.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              !report.probe, (4...1500).contains(report.approved),
              (4...report.approved).contains(report.examples),
              (1...32).contains(report.steps), (1...4096).contains(report.peak)
        else { throw Invalid.receipt }

        if let d = report.delta {
            let changes = d.improved + d.regressed
            guard Set(changes).count == changes.count,
                  changes.allSatisfy({ titles[$0] != nil }) else { throw Invalid.receipt }
            if d.status == "inconclusive" {
                guard changes.isEmpty, d.cases == nil, d.before == nil, d.after == nil,
                      report.benchmark == nil || report.benchmark == benchmarkFingerprint else { throw Invalid.receipt }
            } else {
                guard report.benchmark == benchmarkFingerprint,
                      let count = d.cases, count == titles.count,
                      let before = d.before, let after = d.after,
                      (0...count).contains(before), (0...count).contains(after),
                      d.regressed.count <= before, d.improved.count <= count-before,
                      after == before+d.improved.count-d.regressed.count else { throw Invalid.receipt }
                let computed = !d.regressed.isEmpty ? "regression" : !d.improved.isEmpty ? "improved" : "no_gain"
                guard computed == d.status else { throw Invalid.receipt }
            }
        }
        return report
    }
}
