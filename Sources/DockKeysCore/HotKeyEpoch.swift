/// Carbon event times and GetCurrentEventTime both use seconds since boot.
/// Reject presses queued before a routing change; releases must still be handled.
public struct HotKeyEpoch: Sendable {
    private var cutoff: Double = 0
    public init() {}
    public mutating func advance(to uptime: Double) { cutoff = max(cutoff, uptime) }
    public func acceptsPress(at uptime: Double) -> Bool { uptime > cutoff }
}
