import Foundation

@main struct StoryboardChecks {
    static func main() throws {
        var board = BoltStoryboard()
        try board.add(prompt: "  Purple galaxy  ", preset: "Space", palette: "Orchid", variation: 4)
        try board.add(prompt: "Foggy horizon", preset: "Landscape", palette: "Lagoon", variation: 2)
        let first = board.shots[0].id
        precondition(board.shots[0].prompt == "Purple galaxy")
        board.duration(first, seconds: 20)
        precondition(board.seconds == 9)
        board.move(first, by: 1)
        precondition(board.shots.last?.id == first)
        for _ in 0..<4 { try board.add(prompt: "Abstract", preset: "Abstract", palette: "Dusk", variation: 10001) }
        precondition(board.shots.last?.variation == 9999)
        do {
            try board.add(prompt: "Too many", preset: "", palette: "", variation: 0)
            fatalError("Storyboard cap missing")
        } catch BoltStoryboard.Failure.full {}
        let bytes = try JSONEncoder().encode(board)
        let loaded = try JSONDecoder().decode(BoltStoryboard.self, from: bytes)
        precondition(loaded.shots.map(\.id) == board.shots.map(\.id))
        board.remove(first)
        precondition(board.shots.count == 5 && board.seconds == 15)
        print("PASS storyboard order, duration, local round trip, cap and deletion")
    }
}
