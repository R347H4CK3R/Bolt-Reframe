import Foundation
@main struct BoltMediaSourceChecks {
    static func main() {
        func check(_ yes: Bool,_ why:String) { if !yes { print("FAIL: \(why)"); exit(1) } }
        let page = BoltMediaSource.address(for:"download a video with audio from example.com/watch")!
        check(page.absoluteString=="https://example.com/watch","natural request accepts bare host")
        check(BoltMediaSource.address(for:"Download a video from https://example.com/file.mp4")?.path=="/file.mp4","direct address")
        for input in ["avoid downloading a video from example.com", "download a video from http://example.com", "download a video from https://localhost/a", "download a video from https://192.168.0.1/a", "download a video from https://x.local/a", "download a video from https://user@example.com/a"] {
            check(BoltMediaSource.address(for:input)==nil,"reject \(input)")
        }
        let sample = #"""
        <!-- <video src="/fake-comment.mp4"></video> -->
        <script>let x='<video src="/ignore.mp4"></video>';</script>
        <meta property="og:video" content="https://cdn.example.com/clip.mp4?x=1&amp;y=2">
        <video src="/relative.mov"><source src="/not.mp3"><source src="/protected.m3u8"><source src="//cdn.example.com/clip.m4v"></video>
        """#
        let found=BoltMediaSource.candidates(in:sample,at:page).map(\.absoluteString)
        check(found==["https://example.com/relative.mov","https://cdn.example.com/clip.m4v","https://cdn.example.com/clip.mp4?x=1&y=2"],"real videos and signed query only: \(found)")
        check(BoltMediaSource.candidates(in:String(repeating:"x",count:524289),at:page).isEmpty,"cap document length")
        print("PASS: direct links, public-page candidates, scheme/host validation, and no arbitrary script execution.")
    }
}
