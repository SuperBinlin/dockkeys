import Foundation
import Testing
@testable import DockKeysCore

private let application = ApplicationReference(bundleID: "test.app", path: "/Applications/Test.app", name: "Test")

@Test("Conflicts are rejected and a disabled automatic position makes room")
func collisions() throws {
    var config = Configuration()
    config.manual = [ManualBinding(application: application, shortcut: Shortcut(keyCode: 50, modifiers: Shortcut.command))]
    #expect(throws: ConfigurationError.self) { try BindingPlanner.plan(config, automaticApps: [application]) }
    config.disabledPositions.insert(0)
    let plan = try BindingPlanner.plan(config, automaticApps: [application])
    #expect(plan.count == 1)
    #expect(plan.first?.label == L10n.tr("Manual: %@", "Test"))
}

@Test("Disabled manual bindings keep their settings without reserving keys")
func disabledManual() throws {
    var config = Configuration()
    config.manual = [ManualBinding(application: application, shortcut: Shortcut(keyCode: 50, modifiers: Shortcut.command), enabled: false)]
    #expect(try BindingPlanner.plan(config, automaticApps: [application]).count == 1)
}

@Test("Duplicate enabled manual keys are rejected even for the same app")
func duplicateManual() {
    var config = Configuration(); config.automaticEnabled = false
    let entry = ManualBinding(application: application, shortcut: Shortcut(keyCode: 18, modifiers: Shortcut.option))
    config.manual = [entry, ManualBinding(application: application, shortcut: entry.shortcut)]
    #expect(throws: ConfigurationError.self) { try BindingPlanner.plan(config, automaticApps: []) }
}

@Test("Configuration round trips while invalid files remain intact")
func storage() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = ConfigurationStore(url: folder.appendingPathComponent("config.json"))
    #expect(try store.load() == Configuration())
    var value = Configuration(); value.enabled = true; value.disabledPositions = [2,4]
    value.manual = [ManualBinding(application: application, shortcut: Shortcut(keyCode: 18, modifiers: Shortcut.option))]
    try store.save(value)
    #expect(try store.load() == value)
    let corrupt = Data("broken".utf8); try corrupt.write(to: store.url)
    #expect(throws: (any Error).self) { try store.load() }
    #expect(try Data(contentsOf: store.url) == corrupt)
    try store.backupAndReset()
    #expect(try store.load() == Configuration())
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).contains { $0.hasPrefix("configuration-backup-") })
}

@Test("Acquisition or save failure preserves old bindings and releases additions")
func rollback() throws {
    enum Failure: Error { case rejected }
    var failKey: UInt32?; var released: [UInt32] = []
    let tx = BindingTransaction<UInt32>(acquire: { key in
        if key.keyCode == failKey { throw Failure.rejected }
        return key.keyCode
    }, release: { released.append($0) })
    func item(_ code: UInt32) -> PlannedBinding { PlannedBinding(shortcut: Shortcut(keyCode: code, modifiers: Shortcut.command), application: application, label: "test") }
    try tx.replace(with: [item(18)], persist: {})
    failKey = 20
    #expect(throws: Failure.self) { try tx.replace(with: [item(18),item(19),item(20)], persist: {}) }
    #expect(Set(tx.bindings.keys.map(\.keyCode)) == [18])
    #expect(released == [19])
    failKey = nil; released = []
    #expect(throws: Failure.self) { try tx.replace(with: [item(19)], persist: { throw Failure.rejected }) }
    #expect(Set(tx.bindings.keys.map(\.keyCode)) == [18])
    #expect(released == [19])
    try tx.replace(with: [item(19)], persist: {})
    #expect(Set(tx.bindings.keys.map(\.keyCode)) == [19])
    #expect(released == [19,18])
}

@Test("Malformed duplicate plan never crashes or changes existing registrations")
func malformedTransaction() throws {
    var acquisitions = 0
    let tx = BindingTransaction<Int>(acquire: { _ in acquisitions += 1; return acquisitions }, release: { _ in })
    let key = Shortcut(keyCode: 18, modifiers: Shortcut.option)
    let item = PlannedBinding(shortcut: key, application: application, label: "first")
    try tx.replace(with: [item], persist: {})
    #expect(throws: ConfigurationError.self) { try tx.replace(with: [item,item], persist: {}) }
    #expect(acquisitions == 1)
    #expect(tx.bindings.count == 1)
}

@Test("Replacing an app at the same name and path changes its observed identity")
func replacementIdentity() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let app = root.appendingPathComponent("Same Name.app")
    let contents = app.appendingPathComponent("Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let info = contents.appendingPathComponent("Info.plist")
    func writeID(_ id: String) throws {
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .binary, options: 0).write(to: info)
    }
    try writeID("original.app")
    #expect(ApplicationIdentity.bundleIdentifier(at: app) == "original.app")
    try writeID("replacement.app")
    #expect(ApplicationIdentity.bundleIdentifier(at: app) == "replacement.app")
    try FileManager.default.removeItem(at: info)
    #expect(ApplicationIdentity.bundleIdentifier(at: app) == nil)
}

@Test("An external Dock conflict cannot block a pause-only save, but still blocks resume")
func pauseConflictedProfile() throws {
    var previous = Configuration(); previous.enabled = true
    previous.manual = [ManualBinding(application: application, shortcut: Shortcut(keyCode: 50, modifiers: Shortcut.command))]
    var paused = previous; paused.enabled = false
    #expect(try BindingPlanner.planTransition(from: previous, to: paused, automaticApps: [application]).isEmpty)
    #expect(throws: ConfigurationError.self) { try BindingPlanner.planTransition(from: paused, to: previous, automaticApps: [application]) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = ConfigurationStore(url: folder.appendingPathComponent("config.json"))
    try store.save(paused)
    #expect(try store.load() == paused)
}

@Test("Pausing cannot bypass conflict validation for simultaneous profile edits")
func pauseWithEditsStillValidates() {
    var previous = Configuration(); previous.enabled = true
    var next = previous; next.enabled = false
    next.manual = [ManualBinding(application: application, shortcut: Shortcut(keyCode: 50, modifiers: Shortcut.command))]
    #expect(throws: ConfigurationError.self) { try BindingPlanner.planTransition(from: previous, to: next, automaticApps: [application]) }
}
