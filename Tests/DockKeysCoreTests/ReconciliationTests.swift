import Testing
@testable import DockKeysCore

@Test("Dock growth suspends all bindings and correction restores the current mapping")
func dynamicDockConflict() throws {
    let app = ApplicationReference(bundleID: "test.original", path: "/Original.app", name: "Original")
    let added = ApplicationReference(bundleID: "test.added", path: "/Added.app", name: "Added")
    var config = Configuration(); config.enabled = true
    config.manual = [ManualBinding(application: app, shortcut: Shortcut(keyCode: DockMapping.keyCodes[1], modifiers: Shortcut.command))]
    var live: Set<Shortcut> = []
    let tx = BindingTransaction<Shortcut>(acquire: { key in
        #expect(!live.contains(key)); live.insert(key); return key
    }, release: { key in
        #expect(live.remove(key) != nil)
    })
    try tx.reconcile { try BindingPlanner.plan(config, automaticApps: [app]) }
    #expect(live.count == 2)
    #expect(throws: ConfigurationError.self) {
        try tx.reconcile { try BindingPlanner.plan(config, automaticApps: [app, added]) }
    }
    #expect(live.isEmpty)
    #expect(tx.bindings.isEmpty)
    #expect(config.enabled) // Runtime suspension preserves the user's saved intent.
    config.disabledPositions.insert(1)
    try tx.reconcile { try BindingPlanner.plan(config, automaticApps: [added, app]) }
    let firstKey = Shortcut(keyCode: DockMapping.keyCodes[0], modifiers: Shortcut.command)
    #expect(tx.bindings[firstKey]?.application == added)
    #expect(live.count == 2)
    tx.clear()
    #expect(live.isEmpty)
}

@Test("External registration failure releases both old keys and partial additions")
func externalRegistrationFailure() throws {
    enum Failure: Error { case unavailable }
    let app = ApplicationReference(bundleID: "test.app", path: "/Test.app", name: "Test")
    var live: Set<Shortcut> = []
    let tx = BindingTransaction<Shortcut>(acquire: { key in
        if key.keyCode == 20 { throw Failure.unavailable }
        live.insert(key); return key
    }, release: { live.remove($0) })
    func binding(_ code: UInt32) -> PlannedBinding {
        PlannedBinding(shortcut: Shortcut(keyCode: code, modifiers: Shortcut.option), application: app, label: "Test")
    }
    try tx.reconcile { [binding(18)] }
    #expect(throws: Failure.self) { try tx.reconcile { [binding(19), binding(20)] } }
    #expect(live.isEmpty)
    #expect(tx.bindings.isEmpty)
    try tx.reconcile { [binding(19)] }
    #expect(live == [binding(19).shortcut])
    enum ReadFailure: Error { case dockUnavailable }
    #expect(throws: ReadFailure.self) { try tx.reconcile { throw ReadFailure.dockUnavailable } }
    #expect(live.isEmpty)
    #expect(tx.bindings.isEmpty)
}
