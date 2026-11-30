import Foundation

struct BoltStoryboard: Codable, Equatable {
    enum Failure: Error { case full, invalid }
    struct Shot: Codable, Identifiable, Equatable {
        let id: UUID
        let prompt: String
        let preset: String
        let palette: String
        let variation: Int
        var seconds: Int
    }

    static let maximumShots = 6
    private(set) var shots: [Shot] = []
    var seconds: Int { shots.reduce(0) { $0 + $1.seconds } }

    init() {}
    private enum CodingKeys: String, CodingKey { case shots }
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let value = try container.decode([Shot].self, forKey: .shots)
        guard value.count <= Self.maximumShots, Set(value.map(\.id)).count == value.count,
              value.allSatisfy({ $0.prompt.count <= 240 && $0.preset.count <= 40 && $0.palette.count <= 40
                  && (0...9999).contains($0.variation) && (1...6).contains($0.seconds) }) else { throw Failure.invalid }
        shots = value
    }
    mutating func add(prompt: String, preset: String, palette: String, variation: Int) throws {
        guard shots.count < Self.maximumShots else { throw Failure.full }
        let text = String(prompt.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240))
        shots.append(.init(id: UUID(), prompt: text.isEmpty ? "Untitled shot" : text,
                           preset: String(preset.prefix(40)), palette: String(palette.prefix(40)),
                           variation: min(9999, max(0, variation)), seconds: 3))
    }
    mutating func duration(_ id: UUID, seconds: Int) {
        guard let index = shots.firstIndex(where: { $0.id == id }) else { return }
        shots[index].seconds = min(6, max(1, seconds))
    }
    mutating func move(_ id: UUID, by offset: Int) {
        guard offset == -1 || offset == 1, let index = shots.firstIndex(where: { $0.id == id }) else { return }
        let next = index + offset
        guard shots.indices.contains(next) else { return }
        shots.swapAt(index, next)
    }
    mutating func remove(_ id: UUID) { shots.removeAll { $0.id == id } }
}
