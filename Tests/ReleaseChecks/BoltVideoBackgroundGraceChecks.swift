@MainActor
private final class FakeUIKit {
    var callback: BoltFiniteVideoTransferLease.Action?
    var granted = true
    var expiresDuringBegin = false
    var ended = 0
    var cancellations = 0

    func begin(_ expiration: @escaping BoltFiniteVideoTransferLease.Action) -> BoltFiniteVideoTransferLease.Action? {
        callback = expiration
        if expiresDuringBegin { expiration() }
        guard granted else { return nil }
        return { self.ended += 1 }
    }

    func make() -> BoltFiniteVideoTransferLease {
        BoltFiniteVideoTransferLease(begin: begin, onExpire: { self.cancellations += 1 })
    }
}

@main struct BoltVideoBackgroundGraceChecks {
    @MainActor static func main() {
        let normal = FakeUIKit()
        let completion = normal.make()
        precondition(completion.isActive)
        completion.finish()
        completion.finish()
        normal.callback?()
        precondition(!completion.isActive && !completion.didExpire)
        precondition(normal.ended == 1 && normal.cancellations == 0)

        let expired = FakeUIKit()
        let timed = expired.make()
        expired.callback?()
        expired.callback?()
        timed.finish()
        precondition(!timed.isActive && timed.didExpire)
        precondition(expired.ended == 1 && expired.cancellations == 1)

        let unavailable = FakeUIKit()
        unavailable.granted = false
        let denied = unavailable.make()
        precondition(!denied.isActive && !denied.didExpire)
        unavailable.callback?()
        denied.finish()
        precondition(unavailable.ended == 0 && unavailable.cancellations == 0)

        let early = FakeUIKit()
        early.expiresDuringBegin = true
        let interrupted = early.make()
        precondition(!interrupted.isActive && interrupted.didExpire)
        precondition(early.ended == 1 && early.cancellations == 1)
        print("PASS finite background lease: normal, repeated cleanup, expiry, unavailable, synchronous expiry")
    }
}
