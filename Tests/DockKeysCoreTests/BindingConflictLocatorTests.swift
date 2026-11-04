import Testing
@testable import DockKeysCore

@Test("A Dock/manual conflict reports actionable locations and follows the same enabled positions as the planner")
func dockConflictLocations() throws {
    let app = ApplicationReference(bundleID: "test.app", path: "/Test.app", name: "Test")
    var profile = Configuration()
    let entry = ManualBinding(application: app, shortcut: Shortcut(keyCode: DockMapping.keyCodes[0], modifiers: profile.automaticModifiers))
    profile.manual = [entry]
    let conflicts = BindingConflictLocator.conflicts(in: profile, automaticApps: [app])
    #expect(conflicts.count == 1)
    #expect(conflicts.first?.automaticPositions == [0])
    #expect(conflicts.first?.manualIDs == [entry.id])
    #expect(conflicts.first?.shortcut == entry.shortcut)
    #expect(throws: ConfigurationError.self) { try BindingPlanner.plan(profile, automaticApps: [app]) }
    profile.disabledPositions = [0]
    #expect(BindingConflictLocator.conflicts(in: profile, automaticApps: [app]).isEmpty)
    #expect(try BindingPlanner.plan(profile, automaticApps: [app]).count == 1)
    profile.disabledPositions = []; profile.manual[0].enabled = false
    #expect(BindingConflictLocator.conflicts(in: profile, automaticApps: [app]).isEmpty)
}

@Test("Manual-only conflicts preserve row identities, ignore disabled entries and never change the profile")
func manualConflictLocations() {
    let app = ApplicationReference(bundleID: "test.app", path: "/Test.app", name: "Test")
    let key = Shortcut(keyCode: 8, modifiers: Shortcut.control)
    var profile = Configuration(); profile.automaticEnabled = false
    profile.manual = [ManualBinding(application: app, shortcut: key), ManualBinding(application: app, shortcut: key), ManualBinding(application: app, shortcut: key, enabled: false)]
    let before = profile
    let conflicts = BindingConflictLocator.conflicts(in: profile, automaticApps: [app])
    #expect(profile == before)
    #expect(conflicts.first?.automaticPositions == [])
    #expect(conflicts.first?.manualIDs == Array(profile.manual.prefix(2)).map(\.id))
    profile.manual[0].enabled = false
    #expect(BindingConflictLocator.conflicts(in: profile, automaticApps: [app]).isEmpty)
}
