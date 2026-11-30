import Foundation

struct BoltMoviePlan: Sendable {
    enum Failure: Error { case invalidDuration }
    enum Format: String, CaseIterable, Identifiable, Sendable {
        case wide = "Wide 16:9", vertical = "Vertical 9:16", square = "Square 1:1"
        var id: Self { self }
    }
    struct Frame: Sendable {
        let shot: Int
        let zoom: Double
    }
    let fps: Int32 = 24
    let width: Int
    let height: Int
    let totalFrames: Int
    private let ends: [Int]

    init(durations: [Int], format: Format) throws {
        guard (1...6).contains(durations.count), durations.allSatisfy({ (1...6).contains($0) }) else {
            throw Failure.invalidDuration
        }
        switch format {
        case .wide: width = 1280; height = 720
        case .vertical: width = 720; height = 1280
        case .square: width = 720; height = 720
        }
        var elapsed = 0
        ends = durations.map { elapsed += $0 * 24; return elapsed }
        totalFrames = elapsed
    }

    func frame(_ index: Int) -> Frame? {
        guard index >= 0 && index < totalFrames, let shot = ends.firstIndex(where: { $0 > index }) else { return nil }
        let begin = shot == 0 ? 0 : ends[shot - 1]
        let progress = Double(index - begin) / Double(max(1, ends[shot] - begin - 1))
        let ease = progress * progress * (3 - 2 * progress)
        return Frame(shot: shot, zoom: 1 + 0.12 * ease)
    }
}
