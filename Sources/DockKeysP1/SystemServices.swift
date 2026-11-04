import AppKit
import Carbon
import CoreGraphics
import DockKeysCore

struct AppFailure: LocalizedError {
    let key: String
    var arguments: [CVarArg] = []
    var errorDescription: String? { L10n.text(key, language: L10n.language, arguments: arguments) }
}

enum DockReadFailure: LocalizedError, Equatable {
    case preferencesUnavailable
    var errorDescription: String? { L10n.tr("The Dock could not be read. Restart DockKeys, or turn off automatic mapping to use manual bindings.") }
}

enum KeyLabels {
    static func key(_ code: UInt32) -> String {
        let names: [UInt32: String] = [36:"↩",48:"⇥",49:"Space",51:"⌫",53:"Esc",76:"⌤",123:"←",124:"→",125:"↓",126:"↑"]
        if let name = names[code] { return name }
        let input = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        if let raw = TISGetInputSourceProperty(input, kTISPropertyUnicodeKeyLayoutData) {
            let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
            if let bytes = CFDataGetBytePtr(data) {
                let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
                var state: UInt32 = 0; var length = 0; var chars = [UniChar](repeating: 0, count: 8)
                let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &state, chars.count, &length, &chars)
                if status == noErr, length > 0 { return String(utf16CodeUnits: chars, count: length).uppercased() }
            }
        }
        return "Key \(code)"
    }
    static func text(_ shortcut: Shortcut) -> String {
        let modifiers: [(UInt32, String)] = [(Shortcut.control, "⌃"), (Shortcut.option, "⌥"), (Shortcut.shift, "⇧"), (Shortcut.command, "⌘")]
        let parts = modifiers.filter { shortcut.modifiers & $0.0 != 0 }.map { $0.1 }
        return (parts + [key(shortcut.keyCode)]).joined(separator: " + ")
    }
    static func modifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        (flags.contains(.command) ? Shortcut.command : 0) | (flags.contains(.option) ? Shortcut.option : 0) | (flags.contains(.control) ? Shortcut.control : 0) | (flags.contains(.shift) ? Shortcut.shift : 0)
    }
    static func carbon(_ value: UInt32) -> UInt32 {
        (value & Shortcut.command != 0 ? UInt32(cmdKey) : 0) | (value & Shortcut.option != 0 ? UInt32(optionKey) : 0) | (value & Shortcut.control != 0 ? UInt32(controlKey) : 0) | (value & Shortcut.shift != 0 ? UInt32(shiftKey) : 0)
    }
}

struct DockRead {
    let apps: [ApplicationReference]
    let error: DockReadFailure?
}
func readFixedDock() -> DockRead {
    guard let items = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [[String: Any]] else {
        return DockRead(apps: [], error: .preferencesUnavailable)
    }
    let apps = DockMapping.applications(from: items).map {
        ApplicationReference(bundleID: ApplicationIdentity.bundleIdentifier(at: URL(fileURLWithPath: $0.path)) ?? "", path: $0.path, name: $0.name)
    }
    return DockRead(apps: apps, error: nil)
}

final class ScopedApplication {
    let url: URL
    private let accessing: Bool
    init(_ url: URL) { self.url = url; accessing = url.startAccessingSecurityScopedResource() }
    deinit { if accessing { url.stopAccessingSecurityScopedResource() } }
}

enum AppResolver {
    static func resolve(_ app: ApplicationReference) throws -> ScopedApplication {
        var urls: [URL] = []
        if let bookmark = app.bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) { urls.append(url) }
        }
        urls.append(URL(fileURLWithPath: app.path))
        if !app.bundleID.isEmpty, let relocated = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) { urls.append(relocated) }
        for url in urls {
            let scoped = ScopedApplication(url)
            if !app.bundleID.isEmpty, FileManager.default.fileExists(atPath: url.path), ApplicationIdentity.bundleIdentifier(at: url) == app.bundleID { return scoped }
        }
        throw AppFailure(key: "The original app could not be found: %@. Select it again; apps are never matched by name alone.", arguments: [app.name])
    }
}

final class AppSwitcher {
    private var pending: Set<String> = []
    var onResult: ((String) -> Void)?
    func toggle(_ app: ApplicationReference, completion: ((ApplicationActionOutcome) -> Void)? = nil) {
        guard !pending.contains(app.bundleID) else { return }
        do {
            let scoped = try AppResolver.resolve(app)
            if let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).first {
                let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
                let visible = windows.map { list in list.contains {
                    ($0[kCGWindowOwnerPID as String] as? Int) == Int(running.processIdentifier) && ($0[kCGWindowLayer as String] as? Int) == 0 && ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0
                } }
                if ToggleDecision.shouldHide(isActive: running.isActive, hasVisibleWindow: visible) {
                    _ = running.hide()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                        _ = scoped
                        self?.onResult?(running.isHidden ? L10n.tr("Hidden %@", app.name) : L10n.tr("%@ has not been hidden. Try again.", app.name))
                        completion?(running.isHidden ? .hidden : .failed)
                    }
                    return
                }
            }
            pending.insert(app.bundleID)
            let options = NSWorkspace.OpenConfiguration(); options.activates = true
            NSWorkspace.shared.openApplication(at: scoped.url, configuration: options) { [weak self] running, error in
                DispatchQueue.main.async {
                    _ = scoped
                    self?.pending.remove(app.bundleID)
                    self?.onResult?(error.map { L10n.tr("Could not show %@: %@", app.name, $0.localizedDescription) } ?? L10n.tr("Requested to show %@", app.name))
                    completion?(error == nil && running != nil ? .shown : .failed)
                }
            }
        } catch { onResult?(error.localizedDescription); completion?(.failed) }
    }
}

final class HotKeyCenter {
    struct Token { let ref: EventHotKeyRef; let id: UInt32 }
    private var handler: EventHandlerRef?
    private var nextID: UInt32 = 1
    private var keys: [UInt32: Shortcut] = [:]
    private var gate = PressGate()
    private var epoch = HotKeyEpoch()
    var onPress: ((PlannedBinding) -> Void)?
    private(set) var transaction: BindingTransaction<Token>!
    init() throws {
        transaction = BindingTransaction(acquire: { [weak self] key in
            guard let self else { throw AppFailure(key: "The shortcut service has stopped.") }; return try self.acquire(key)
        }, release: { [weak self] token in
            UnregisterEventHotKey(token.ref); self?.keys.removeValue(forKey: token.id)
        })
        var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)), EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<HotKeyCenter>.fromOpaque(context).takeUnretainedValue()
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == 0x444B5031, let key = owner.keys[id.id] else { return OSStatus(eventNotHandledErr) }
            let identity = key.keyCode | (key.modifiers << 16)
            if GetEventKind(event) == UInt32(kEventHotKeyReleased) { owner.gate.release(identity) }
            else if owner.epoch.acceptsPress(at: GetEventTime(event)), owner.gate.press(identity), let binding = owner.transaction.bindings[key] { owner.onPress?(binding) }
            return noErr
        }, types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else { throw AppFailure(key: "Could not install the shortcut handler: %d", arguments: [result]) }
    }
    private func acquire(_ key: Shortcut) throws -> Token {
        let id = nextID; nextID += 1
        var ref: EventHotKeyRef?
        let result = RegisterEventHotKey(key.keyCode, KeyLabels.carbon(key.modifiers), EventHotKeyID(signature: 0x444B5031, id: id), GetApplicationEventTarget(), 0, &ref)
        guard result == noErr, let ref else { throw AppFailure(key: "Could not register %@ (%d). It may be used by macOS or another app. Your previous settings were kept.", arguments: [KeyLabels.text(key), result]) }
        keys[id] = key
        return Token(ref: ref, id: id)
    }
    func replace(_ plan: [PlannedBinding], persist: () throws -> Void = {}) throws {
        let previous = transaction.bindings
        try transaction.replace(with: plan, persist: persist)
        if previous != transaction.bindings { epoch.advance(to: GetCurrentEventTime()) }
    }
    func reconcile(makePlan: () throws -> [PlannedBinding]) throws {
        let previous = transaction.bindings
        do {
            try transaction.reconcile(makePlan: makePlan)
            if previous != transaction.bindings { epoch.advance(to: GetCurrentEventTime()) }
        } catch {
            gate.reset(); epoch.advance(to: GetCurrentEventTime())
            throw error
        }
    }
    func clear() { transaction.clear(); gate.reset(); epoch.advance(to: GetCurrentEventTime()) }
    var count: Int { transaction.bindings.count }
    deinit { clear(); if let handler { RemoveEventHandler(handler) } }
}
