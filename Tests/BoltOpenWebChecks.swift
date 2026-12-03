import Foundation
@main struct BoltOpenWebChecks {
    @MainActor static func main() {
        func check(_ pass: Bool, _ why: String) { if !pass { print("FAIL: \(why)"); exit(1) } }
        let query=" C++ & q=1#notes "
        check(BoltOpenWeb.url(for:query,mode:.offline,includeAdultResults:true)==nil,"Offline denies every query")
        check(BoltOpenWeb.url(for:"   ",mode:.auto,includeAdultResults:false)==nil,"blank query")
        let normal=BoltOpenWeb.url(for:query,mode:.auto,includeAdultResults:false)!
        let mature=BoltOpenWeb.url(for:"sexual wellness",mode:.auto,includeAdultResults:true)!
        let c=URLComponents(url:normal,resolvingAgainstBaseURL:false)!
        check(c.scheme=="https" && c.host=="duckduckgo.com" && c.fragment==nil,"pinned HTTPS provider")
        check(c.queryItems==[URLQueryItem(name:"q",value:"C++ & q=1#notes"),URLQueryItem(name:"kp",value:"-1")],"query stays one field")
        check(normal.absoluteString.contains("C%2B%2B"),"literal plus is preserved")
        check(URLComponents(url:mature,resolvingAgainstBaseURL:false)?.queryItems?.last?.value=="-2","mature opt-in")
        check(BoltOpenWeb.url(for:"query "+String(UnicodeScalar(0)),mode:.auto,includeAdultResults:true)==nil,"NUL rejected")
        let longQuery = String(repeating: "élan + 日本語 ", count: 85) + "end"
        check(longQuery.utf8.count > 850, "regression case exceeds the former app limit")
        for adult in [false, true] {
            guard let url = BoltOpenWeb.url(for:longQuery,mode:.auto,includeAdultResults:adult) else {
                check(false,"long browser search must not be stopped by an app cap")
                return
            }
            let items = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems
            check(items == [URLQueryItem(name:"q",value:longQuery), URLQueryItem(name:"kp",value:adult ? "-2" : "-1")], "long query sent in full with selected filtering")
            check(BoltOpenWeb.url(for:longQuery,mode:.offline,includeAdultResults:adult)==nil,"long query never leaves Offline")
        }
        print("PASS: open-web URL encoding, opt-in mature results, and hard Offline gate.")
    }
}
