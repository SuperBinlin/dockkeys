import Testing
@testable import DockKeysCore

@Test("A new installation is not confused with an intentional pause; Command remains the default")
func firstEnableStatus() {
    #expect(Configuration().automaticModifiers == Shortcut.command)
    #expect(RuntimeStatus.resolve(enabled: false, hasEnabledBefore: false, activeCount: 0) == .notEnabled)
    #expect(RuntimeStatus.resolve(enabled: false, hasEnabledBefore: true, activeCount: 0) == .paused)
    #expect(RuntimeStatus.resolve(enabled: true, hasEnabledBefore: false, activeCount: 11) == .running(11))
    #expect(RuntimeStatus.resolve(enabled: true, hasEnabledBefore: true, pauseReason: .conflict, activeCount: 0) == .suspended(.conflict))
}

@Test("A requested pause and recording never display a previous conflict as current")
func currentPauseOverridesPreviousConflict() {
    #expect(RuntimeStatus.resolve(enabled: true, pauseReason: .conflict, activeCount: 0) == .suspended(.conflict))
    #expect(RuntimeStatus.resolve(enabled: false, pauseReason: .conflict, activeCount: 0) == .paused)
    #expect(RuntimeStatus.resolve(recording: true, enabled: true, pauseReason: .conflict, activeCount: 0) == .recording)
    #expect(RuntimeStatus.resolve(enabled: true, activeCount: 3) == .running(3))
}

@Test("Unavailable applications do not misrepresent remaining live shortcuts as globally paused")
func unavailableApplications() {
    #expect(RuntimeStatus.resolve(enabled: true, activeCount: 2, unavailableCount: 1) == .partiallyAvailable(active: 2, unavailable: 1))
    #expect(RuntimeStatus.resolve(enabled: true, activeCount: 0, unavailableCount: 1) == .applicationsUnavailable(1))
    #expect(RuntimeStatus.resolve(enabled: true, activeCount: 0) == .noBindings)
    #expect(RuntimeStatus.resolve(configurationLoaded: false, enabled: false, activeCount: 0) == .configurationUnavailable)
    #expect(RuntimeStatus.resolve(serviceAvailable: false, enabled: true, activeCount: 0) == .serviceUnavailable)
}

@Test("Disabling Dock mapping releases only automatic keys and re-enabling uses the current Dock")
func automaticMappingPauseContract() throws {
    let first = ApplicationReference(bundleID: "test.first", path: "/First.app", name: "First")
    let second = ApplicationReference(bundleID: "test.second", path: "/Second.app", name: "Second")
    let manualKey = Shortcut(keyCode: 8, modifiers: Shortcut.control | Shortcut.option)
    var profile = Configuration(); profile.enabled = true
    profile.manual = [ManualBinding(application: first, shortcut: manualKey)]
    var live: Set<Shortcut> = []
    let registrations = BindingTransaction<Shortcut>(acquire: { live.insert($0); return $0 }, release: { live.remove($0) })
    try registrations.replace(with: BindingPlanner.plan(profile, automaticApps: [first, second]), persist: {})
    #expect(live.count == 3)
    profile.automaticEnabled = false
    try registrations.replace(with: BindingPlanner.plan(profile, automaticApps: [second, first]), persist: {})
    #expect(live == [manualKey])
    #expect(profile.manual.count == 1)
    profile.automaticEnabled = true
    try registrations.replace(with: BindingPlanner.plan(profile, automaticApps: [second, first]), persist: {})
    let firstPosition = Shortcut(keyCode: DockMapping.keyCodes[0], modifiers: profile.automaticModifiers)
    #expect(registrations.bindings[firstPosition]?.application == second)
    #expect(live.contains(manualKey))
    registrations.clear()
    #expect(live.isEmpty)
}
