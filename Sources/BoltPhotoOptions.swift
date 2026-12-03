import Foundation

struct BoltPhotoOptions: Sendable {
    enum Quality: String, CaseIterable, Identifiable, Sendable {
        case draft = "Fast draft", balanced = "Balanced", detail = "More detail"
        var id: Self { self }
        var steps: Int {
            switch self {
            case .draft: 12
            case .balanced: 20
            case .detail: 28
            }
        }
    }
    let prompt: String
    let avoid: String
    let seed: UInt32
    let quality: Quality
    var steps: Int { quality.steps }

    init?(prompt: String, avoid: String, seed: String, quality: Quality) {
        let p=prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let n=avoid.trimmingCharacters(in: .whitespacesAndNewlines)
        let seedText=seed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty,
              !p.utf8.contains(0), !n.utf8.contains(0),
              (1...10).contains(seedText.utf8.count),
              seedText.utf8.allSatisfy({ (48...57).contains($0) }), let seedNumber=UInt32(seedText)
        else { return nil }
        self.prompt=p
        self.avoid=n
        self.seed=seedNumber
        self.quality=quality
    }
}
