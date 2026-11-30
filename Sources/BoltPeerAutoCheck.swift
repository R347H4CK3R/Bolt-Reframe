enum BoltPeerAutoCheck {
    static func isAllowed(enabled: Bool, online: Bool, paired: Bool, visible: Bool) -> Bool {
        enabled && online && paired && visible
    }
}
