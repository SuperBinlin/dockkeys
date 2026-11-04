import Testing
@testable import DockKeysCore

@Test("Translating labels preserves guide progress and in-flight results for the same app and key")
func guideSurvivesLanguageChange() throws {
    var guide = QuickStartGuide()
    let original = guideBinding()
    guide.updateTarget(original)
    let first = try #require(guide.attempt(for: original))
    guide.receive(.shown, for: first)
    let second = try #require(guide.attempt(for: original))
    var app = original.application; app.name = "Translated Name"
    let translated = PlannedBinding(shortcut: original.shortcut, application: app, label: "Translated Label")
    guide.updateTarget(translated)
    #expect(guide.stage == .hide)
    guide.receive(.hidden, for: second)
    #expect(guide.stage == .completed)
}

private func guideBinding(_ name: String = "First", key: UInt32 = 50) -> PlannedBinding {
    PlannedBinding(shortcut: Shortcut(keyCode: key, modifiers: Shortcut.option),
        application: ApplicationReference(bundleID: "test.\(name)", path: "/\(name).app", name: name), label: name)
}

@Test("The guide needs a successful show then hide of the prompted binding")
func guideLearnsFromSuccessfulActions() throws {
    var guide = QuickStartGuide(); let binding = guideBinding(); guide.updateTarget(binding)
    #expect(guide.attempt(for: guideBinding("Other", key: 18)) == nil)
    let attempt = try #require(guide.attempt(for: binding))
    guide.receive(.failed, for: attempt); #expect(guide.stage == .open)
    guide.receive(.hidden, for: attempt); #expect(guide.stage == .open)
    guide.receive(.shown, for: attempt); #expect(guide.stage == .hide)
    guide.receive(.hidden, for: attempt); #expect(guide.stage == .hide)
    let second = try #require(guide.attempt(for: binding))
    guide.receive(.failed, for: second); #expect(guide.stage == .hide)
    guide.receive(.hidden, for: second); #expect(guide.stage == .completed)
    guide.receive(.shown, for: second); #expect(guide.stage == .completed)
    #expect(guide.attempt(for: binding) == nil)
}

@Test("Changed Dock targets and restarted guides ignore late application results")
func guideIgnoresLateResults() throws {
    var guide = QuickStartGuide(); let original = guideBinding(); guide.updateTarget(original)
    let old = try #require(guide.attempt(for: original))
    guide.updateTarget(guideBinding("Replacement"))
    guide.receive(.shown, for: old); #expect(guide.stage == .open)
    guide.updateTarget(original)
    let beforeRestart = try #require(guide.attempt(for: original))
    guide.restart(); guide.receive(.shown, for: beforeRestart); #expect(guide.stage == .open)
    let current = try #require(guide.attempt(for: original))
    guide.receive(.shown, for: current); #expect(guide.stage == .hide)
    guide.updateTarget(nil); guide.receive(.hidden, for: current)
    #expect(guide.stage == .open)
}
