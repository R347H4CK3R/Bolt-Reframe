import Foundation

@main struct StoryboardMovieChecks {
    static func main() throws {
        let clip = try BoltMoviePlan(durations: [1, 6, 3], format: .wide)
        precondition(clip.fps == 24 && clip.totalFrames == 240)
        precondition(clip.width == 1280 && clip.height == 720)
        precondition(clip.frame(0)?.shot == 0 && clip.frame(23)?.shot == 0)
        precondition(clip.frame(24)?.shot == 1 && clip.frame(168)?.shot == 2)
        precondition(clip.frame(240) == nil && clip.frame(-1) == nil)
        precondition(clip.frame(24)?.zoom == 1 && (clip.frame(167)?.zoom ?? 0) > 1.11)
        let vertical = try BoltMoviePlan(durations: [2], format: .vertical)
        precondition(vertical.width == 720 && vertical.height == 1280)
        for bad in [[], [0], [7], Array(repeating: 1, count: 7)] {
            do { _ = try BoltMoviePlan(durations: bad, format: .square); fatalError("Bad length accepted") }
            catch BoltMoviePlan.Failure.invalidDuration {}
        }
        print("PASS movie frame count, aspect ratio, temporal boundaries and camera motion")
    }
}
