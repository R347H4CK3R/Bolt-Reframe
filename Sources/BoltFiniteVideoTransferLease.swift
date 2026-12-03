/// One finite OS assertion for an in-progress video transfer. No persistent jobs or retry.
@MainActor
final class BoltFiniteVideoTransferLease {
    typealias Action = @MainActor @Sendable () -> Void
    private var release: Action?
    private var live = true
    private(set) var didExpire = false
    var isActive: Bool { live && release != nil }

    init(begin: (@escaping Action) -> Action?, onExpire: @escaping Action) {
        let end = begin { [weak self] in
            guard let self, self.live else { return }
            self.didExpire = true
            onExpire()
            self.finish()
        }
        if live {
            release = end
            if end == nil { live = false }
        } else {
            end?()
        }
    }

    func finish() {
        live = false
        let end = release
        release = nil
        end?()
    }
}
