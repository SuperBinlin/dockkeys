import Foundation

public enum ApplicationActionOutcome { case shown, hidden, failed }

/// Advances only for a successful action belonging to the current target and guide session.
public struct QuickStartGuide {
    public enum Stage { case open, hide, completed }
    public struct Attempt {
        fileprivate let session: UUID
        fileprivate let binding: PlannedBinding
        fileprivate let stage: Stage
    }
    public private(set) var stage: Stage = .open
    public private(set) var target: PlannedBinding?
    private var session = UUID()
    public init() {}
    public mutating func restart() { session = UUID(); stage = .open }
    public mutating func updateTarget(_ target: PlannedBinding?) {
        let unchanged = sameTarget(self.target, target)
        self.target = target
        if !unchanged { restart() }
    }
    public func attempt(for binding: PlannedBinding) -> Attempt? {
        guard sameTarget(binding, target), stage != .completed else { return nil }
        return Attempt(session: session, binding: binding, stage: stage)
    }
    public mutating func receive(_ outcome: ApplicationActionOutcome, for attempt: Attempt) {
        guard attempt.session == session, sameTarget(attempt.binding, target), attempt.stage == stage, stage != .completed else { return }
        switch outcome {
        case .shown: stage = .hide
        case .hidden: if stage == .hide { stage = .completed }
        case .failed: break
        }
    }
    private func sameTarget(_ lhs: PlannedBinding?, _ rhs: PlannedBinding?) -> Bool {
        guard let lhs, let rhs else { return lhs == nil && rhs == nil }
        return lhs.shortcut == rhs.shortcut && lhs.application.bundleID == rhs.application.bundleID
            && lhs.application.path == rhs.application.path && lhs.application.bookmark == rhs.application.bookmark
    }
}
