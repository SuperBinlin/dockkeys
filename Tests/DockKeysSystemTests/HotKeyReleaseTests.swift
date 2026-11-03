import Carbon
import Testing
import DockKeysCore
@testable import DockKeys

@Test("Carbon registrations are released by pause, removal and external failure")
@MainActor
func carbonRelease() throws {
    let center = try HotKeyCenter()
    defer { center.clear() }
    // F19 with Control+Option+Shift avoids taking over normal text/navigation keys.
    let key = Shortcut(keyCode: 80, modifiers: Shortcut.control | Shortcut.option | Shortcut.shift)
    let app = ApplicationReference(bundleID: "test.app", path: "/Test.app", name: "Test")
    let item = PlannedBinding(shortcut: key, application: app, label: "Test")
    func probe() -> OSStatus {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(key.keyCode, KeyLabels.carbon(key.modifiers), EventHotKeyID(signature: 0x444B5453, id: 1), GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        if let ref { UnregisterEventHotKey(ref) }
        return status
    }
    // Fail explicitly if the environment already owns this combination.
    try #require(probe() == noErr)
    try center.replace([item])
    #expect(probe() == OSStatus(eventHotKeyExistsErr))
    center.clear()
    #expect(center.count == 0)
    #expect(probe() == noErr)
    try center.replace([item])
    try center.replace([])
    #expect(probe() == noErr)
    try center.replace([item])
    enum Failure: Error { case dockRead }
    #expect(throws: Failure.self) { try center.reconcile { throw Failure.dockRead } }
    #expect(center.count == 0)
    #expect(probe() == noErr)
    try center.reconcile { [item] }
    #expect(probe() == OSStatus(eventHotKeyExistsErr))
    center.clear()
    #expect(probe() == noErr)
}
