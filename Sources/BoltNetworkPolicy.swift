import Foundation

enum BoltConnectionMode: String, CaseIterable, Identifiable {
    case auto, offline
    var id: Self { self }
    var title: String { self == .auto ? "Auto" : "Offline" }
}

enum BoltConnectionError: LocalizedError {
    case offline, response
    var errorDescription: String? {
        switch self {
        case .offline: "Offline mode is on."
        case .response: "The online source did not return a usable response."
        }
    }
}

@MainActor
final class BoltConnectionGate {
    private let defaults: UserDefaults
    private static let setting = "bolt.connection.mode"
    private var operations: [UUID: () -> Void] = [:]
    private(set) var mode: BoltConnectionMode

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = defaults.string(forKey:Self.setting).flatMap(BoltConnectionMode.init(rawValue:)) ?? .auto
    }

    func set(_ next: BoltConnectionMode) {
        guard next != mode else { return }
        mode = next
        defaults.set(next.rawValue,forKey:Self.setting)
        if next == .offline {
            let active = Array(operations.values)
            operations.removeAll()
            for cancel in active { cancel() }
        }
    }

    func begin(cancel: @escaping () -> Void) throws -> UUID {
        guard mode == .auto else { throw BoltConnectionError.offline }
        try Task.checkCancellation()
        let id = UUID()
        operations[id] = cancel
        return id
    }

    func assertCurrent(_ id: UUID) throws {
        try Task.checkCancellation()
        guard mode == .auto, operations[id] != nil else { throw CancellationError() }
    }

    func end(_ id: UUID) { operations.removeValue(forKey:id) }
}
