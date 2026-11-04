import AppKit
import Testing
@testable import DockKeys

@MainActor
private final class NavigationTarget: NSObject {
    var selections: [Int] = []
    @objc func changed(_ sender: NSSegmentedControl) { selections.append(sender.selectedSegment) }
}

@Test("Focused settings navigation changes pages with arrows and activates with Space")
@MainActor
func settingsKeyboardNavigation() throws {
    _ = NSApplication.shared
    let target = NavigationTarget()
    let navigation = SettingsNavigationControl(labels: ["自动映射", "手动绑定"], trackingMode: .selectOne,
        target: target, action: #selector(NavigationTarget.changed(_:)))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.contentView = navigation
    #expect(window.makeFirstResponder(navigation))
    navigation.selectedSegment = 0
    func press(_ keyCode: UInt16) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
        window.sendEvent(event)
    }
    try press(124)
    #expect(navigation.selectedSegment == 1)
    #expect(target.selections == [1])
    try press(49)
    #expect(target.selections == [1, 1])
    try press(124) // Keep the last page selected at the right boundary.
    #expect(target.selections == [1, 1])
    try press(123)
    #expect(navigation.selectedSegment == 0)
    #expect(target.selections == [1, 1, 0])
    #expect(window.firstResponder === navigation)
}
