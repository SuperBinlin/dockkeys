import Testing
@testable import DockKeysCore

@Test("Active but minimized/no-window applications reopen on the first press")
func activeWithoutWindow() {
    #expect(!ToggleDecision.shouldHide(isActive: true, hasVisibleWindow: false))
}
@Test("Unknown visibility never hides an application")
func unknownVisibility() {
    #expect(!ToggleDecision.shouldHide(isActive: true, hasVisibleWindow: nil))
}
@Test("Visible foreground application hides; background application reopens")
func foregroundVersusBackground() {
    #expect(ToggleDecision.shouldHide(isActive: true, hasVisibleWindow: true))
    #expect(!ToggleDecision.shouldHide(isActive: false, hasVisibleWindow: true))
}
