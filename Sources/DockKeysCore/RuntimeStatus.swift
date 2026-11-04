/// Why an externally refreshed binding plan had to release all shortcuts.
public enum RuntimePauseReason: Equatable, Sendable {
    case conflict
    case dockUnavailable
    case shortcutsUnavailable
}

/// Describes actual registration availability, independently of the user's saved enable intent.
public enum RuntimeStatus: Equatable, Sendable {
    case configurationUnavailable
    case serviceUnavailable
    case recording
    case notEnabled
    case paused
    case suspended(RuntimePauseReason)
    case running(Int)
    case partiallyAvailable(active: Int, unavailable: Int)
    case applicationsUnavailable(Int)
    case noBindings

    public static func resolve(configurationLoaded: Bool = true, serviceAvailable: Bool = true,
                               recording: Bool = false, enabled: Bool, hasEnabledBefore: Bool = true,
                               pauseReason: RuntimePauseReason? = nil,
                               activeCount: Int, unavailableCount: Int = 0) -> Self {
        guard configurationLoaded else { return .configurationUnavailable }
        guard serviceAvailable else { return .serviceUnavailable }
        if recording { return .recording }
        guard enabled else { return hasEnabledBefore ? .paused : .notEnabled }
        if let pauseReason { return .suspended(pauseReason) }
        if activeCount > 0 {
            return unavailableCount > 0 ? .partiallyAvailable(active: activeCount, unavailable: unavailableCount) : .running(activeCount)
        }
        return unavailableCount > 0 ? .applicationsUnavailable(unavailableCount) : .noBindings
    }
}
