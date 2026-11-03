/// Keeps existing registrations live until all new keys and persistence succeed.
/// Used on the application main thread; callbacks must not run a nested event loop.
public final class BindingTransaction<Token> {
    private var registrations: [Shortcut: Token] = [:]
    public private(set) var bindings: [Shortcut: PlannedBinding] = [:]
    private let acquire: (Shortcut) throws -> Token
    private let release: (Token) -> Void
    public init(acquire: @escaping (Shortcut) throws -> Token, release: @escaping (Token) -> Void) {
        self.acquire = acquire; self.release = release
    }
    public func replace(with plan: [PlannedBinding], persist: () throws -> Void) throws {
        var next: [Shortcut: PlannedBinding] = [:]
        for item in plan {
            if let previous = next[item.shortcut] { throw ConfigurationError.conflict(previous.label, item.label) }
            next[item.shortcut] = item
        }
        var additions: [Shortcut: Token] = [:]
        do {
            for item in plan where registrations[item.shortcut] == nil { additions[item.shortcut] = try acquire(item.shortcut) }
            try persist()
        } catch {
            for token in additions.values { release(token) }
            throw error
        }
        for (key, token) in registrations where next[key] == nil { release(token) }
        registrations = registrations.filter { next[$0.key] != nil }
        registrations.merge(additions) { old, _ in old }
        bindings = next
    }
    /// External changes invalidate positional mappings. Unlike a user edit, failure
    /// must release every old key rather than roll back to a stale Dock snapshot.
    public func reconcile(makePlan: () throws -> [PlannedBinding]) throws {
        do { try replace(with: makePlan(), persist: {}) }
        catch { clear(); throw error }
    }

    public func clear() {
        for token in registrations.values { release(token) }
        registrations.removeAll(); bindings.removeAll()
    }
}
