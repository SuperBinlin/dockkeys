import Testing
@testable import DockKeysCore

@Test("A long press causes one action, then release permits the next press")
func longPress() {
    var gate = PressGate()
    var actions = 0
    for _ in 0..<100 { if gate.press(50) { actions += 1 } }
    #expect(actions == 1)
    gate.release(50)
    let outcome1 = gate.press(50)
    #expect(outcome1)
}

@Test("Independent keys and unrelated releases preserve the held key")
func independentKeys() {
    var gate = PressGate()
    let outcome2 = gate.press(18)
    #expect(outcome2)
    let outcome3 = gate.press(19)
    #expect(outcome3)
    gate.release(20)
    let outcome4 = gate.press(18)
    #expect(!outcome4)
    gate.release(19)
    let outcome5 = gate.press(18)
    #expect(!outcome5)
    let outcome6 = gate.press(19)
    #expect(outcome6)
}

@Test("Reset permits a new session after disabling shortcuts")
func resetSession() {
    var gate = PressGate()
    let outcome7 = gate.press(18)
    #expect(outcome7)
    gate.reset()
    let outcome8 = gate.press(18)
    #expect(outcome8)
}
