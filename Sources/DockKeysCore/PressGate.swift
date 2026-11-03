/// One action per physical key down/up cycle. A mapping refresh must not clear held keys.
public struct PressGate: Sendable {
    private var held = Set<UInt32>()
    public init() {}
    public mutating func press(_ key: UInt32) -> Bool { held.insert(key).inserted }
    public mutating func release(_ key: UInt32) { held.remove(key) }
    public mutating func reset() { held.removeAll() }
}
