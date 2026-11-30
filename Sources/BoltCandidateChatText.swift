enum BoltCandidateChatText: String, CaseIterable, Identifiable {
    case standard
    case large

    var id: Self { self }
    var label: String { self == .large ? "Larger" : "Standard" }
    var requestJSON: String { "{\"schema\":1,\"chatText\":\"\(rawValue)\"}" }
}
