import Foundation

@main
struct LearningReportTests {
    static func main() throws {
        let fixture = """
        {"approved_sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","benchmark_sha256":"8dbabae1bca4e32e9630ef02aef25a036698ea57cb9ccadf79019fc4f202c95a","approved_examples":18,"training_examples":16,"completed_steps":8,"peak_reserved_mib":2980,"probe":false,"learning":{"status":"improved","improved":["project-search"],"regressed":[],"before_passed":4,"after_passed":5,"cases":5}}
        """
        let valid = try LearningReport.validated(Data(fixture.utf8))
        precondition(valid.delta?.after == 5 && valid.delta?.before == 4)
        for bad in [
            fixture.replacingOccurrences(of: "\"probe\":false", with: "\"probe\":true"),
            fixture.replacingOccurrences(of: "\"after_passed\":5", with: "\"after_passed\":4"),
            fixture.replacingOccurrences(of: "project-search", with: "run-private-command"),
            fixture.replacingOccurrences(of: "\"approved_examples\":18", with: "\"approved_examples\":3")
        ] {
            if (try? LearningReport.validated(Data(bad.utf8))) != nil { fatalError("Invalid import accepted") }
        }
        print("PASS Bolt learning receipt validation")
    }
}
