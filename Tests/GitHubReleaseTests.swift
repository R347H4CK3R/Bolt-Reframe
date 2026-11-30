import Foundation

@main
struct GitHubReleaseTests {
    static func main() throws {
        let query = BoltReleaseQuery.parse("Latest GitHub release hashicorp/terraform")!
        precondition(query.url?.absoluteString == "https://api.github.com/repos/hashicorp/terraform/releases/latest")
        precondition(BoltReleaseQuery.parse("latest release hashicorp/terraform please") == nil)
        for bad in ["latest release ../foo","latest release evil.com/user/repo","latest release foo/%2E%2E","latest release /repo","latest release owner/repo?debug","latest release -owner/repo","latest release owner/.."] {
            precondition(BoltReleaseQuery.parse(bad) == nil)
        }
        let ok = #"{"tag_name":"v1.2.3","published_at":"2026-11-30T02:00:00Z","draft":false,"prerelease":false,"html_url":"https://github.com/hashicorp/terraform/releases/tag/v1.2.3"}"#
        let result = try query.decode(Data(ok.utf8))
        precondition(result.tag == "v1.2.3" && result.day == "2026-11-30")
        for unsafe in [ok.replacingOccurrences(of:"github.com/hashicorp",with:"evil.github.com/hashicorp"),
                       ok.replacingOccurrences(of:"hashicorp/terraform/releases",with:"other/terraform/releases"),
                       ok.replacingOccurrences(of:#""prerelease":false"#,with:#""prerelease":true"#),
                       ok.replacingOccurrences(of:"/tag/v1.2.3",with:"/tag/v1.2.3?token=x")] {
            do { _ = try query.decode(Data(unsafe.utf8)); preconditionFailure("Accepted hostile or nonstable reply") }
            catch BoltReleaseError.unverified {}
        }
        print("PASS: explicit repo-only queries, stable published release, pinned canonical source")
    }
}
