import Testing
@testable import DockKeysCore

@Test("Queued presses never activate the new target after a routing change")
func stalePressAfterReorder() {
    var epoch = HotKeyEpoch()
    var activated: [String] = []
    epoch.advance(to: 100)
    if epoch.acceptsPress(at: 105) { activated.append("old target") }
    epoch.advance(to: 110)
    if epoch.acceptsPress(at: 108) { activated.append("wrong new target") }
    if epoch.acceptsPress(at: 110) { activated.append("ambiguous same-tick target") }
    if epoch.acceptsPress(at: 111) { activated.append("new target") }
    #expect(activated == ["old target", "new target"])
}

@Test("Old release events may clear held state even after the press epoch changes")
func releaseAcrossEpoch() {
    var epoch = HotKeyEpoch(); var gate = PressGate()
    let first = gate.press(50)
    #expect(first)
    epoch.advance(to: 110)
    #expect(!epoch.acceptsPress(at: 105))
    gate.release(50) // Release is deliberately not filtered by epoch.
    let next = gate.press(50)
    #expect(next && epoch.acceptsPress(at: 120))
}
