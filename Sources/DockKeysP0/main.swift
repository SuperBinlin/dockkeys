import AppKit
import Carbon
import CoreGraphics
import Darwin
import DockKeysCore

// Metadata only: no window images or titles, and no permission request.
func visibleWindowCount(for pid: pid_t) -> Int? {
    guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
    return windows.filter {
        ($0[kCGWindowOwnerPID as String] as? Int) == Int(pid) &&
        ($0[kCGWindowLayer as String] as? Int) == 0 &&
        ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0
    }.count
}

if CommandLine.arguments.contains("--window-probe") {
    _ = NSApplication.shared
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.AppStore").first
    var result: [String: Any] = ["running": running != nil]
    if let running {
        result["active"] = running.isActive
        result["hidden"] = running.isHidden
        result["visibleWindowCount"] = visibleWindowCount(for: running.processIdentifier) ?? -1
    }
    print(String(data: try! JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]), encoding: .utf8)!)
    exit(0)
}

struct DockSnapshot {
    let apps: [DockApp]
    let source: String
    let error: String?
}
func readDock() -> DockSnapshot {
    // CFPreferences is attempted first. A sandbox may expose only an empty domain.
    let domain = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [[String: Any]]
    var items = domain
    var source = "CFPreferences"
    var failure: String?
    if items == nil {
        source = "Dock plist (read-only)"
        guard let entry = getpwuid(getuid()), let home = entry.pointee.pw_dir else {
            return DockSnapshot(apps: [], source: source, error: "Cannot resolve real user home")
        }
        let url = URL(fileURLWithPath: String(cString: home)).appendingPathComponent("Library/Preferences/com.apple.dock.plist")
        do {
            let data = try Data(contentsOf: url)
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            items = plist?["persistent-apps"] as? [[String: Any]]
        } catch { failure = String(describing: error) }
    }
    guard let items else { return DockSnapshot(apps: [], source: source, error: failure ?? "persistent-apps unavailable") }
    return DockSnapshot(apps: DockMapping.applications(from: items), source: source, error: nil)
}

if CommandLine.arguments.contains("--probe") {
    let snapshot = readDock()
    let result: [String: Any] = ["source": snapshot.source, "error": snapshot.error ?? "", "apps": snapshot.apps.map { ["name": $0.name, "path": $0.path] }]
    print(String(data: try! JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]), encoding: .utf8)!)
    exit(snapshot.error == nil ? 0 : 1)
}

// Uses the same openApplication call as the UI, without hotkey synthesis.
// Intended for observing an already minimized/closed/fullscreen App Store window.
if CommandLine.arguments.contains("--reopen-probe") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let config = NSWorkspace.OpenConfiguration(); config.activates = true
    var finished = false
    func finish(_ result: [String: Any], code: Int32) {
        guard !finished else { return }; finished = true
        let data = try! JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        print(String(data: data, encoding: .utf8)!); fflush(stdout); exit(code)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 15) { finish(["timeout": true], code: 2) }
    NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/App Store.app"), configuration: config) { running, error in
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if let error { finish(["error": error.localizedDescription], code: 1); return }
            guard let running else { finish(["error": "No application returned"], code: 1); return }
            finish(["pid": running.processIdentifier, "active": running.isActive, "hidden": running.isHidden, "note": "Window visibility must be checked separately"], code: running.isActive && !running.isHidden ? 0 : 1)
        }
    }
    app.run()
}

// Independent system API experiment: no Dock dependency and no synthetic input.
if CommandLine.arguments.contains("--capability-smoke") {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let previous = NSWorkspace.shared.frontmostApplication
    var results: [String: Any] = [:]
    var ref: EventHotKeyRef?
    let registration = RegisterEventHotKey(36, UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x444B5430, id: 1), GetApplicationEventTarget(), 0, &ref)
    results["registerStatus"] = registration
    if let ref { results["unregisterStatus"] = UnregisterEventHotKey(ref) }
    let url = URL(fileURLWithPath: "/System/Applications/Calculator.app")
    results["initiallyRunning"] = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.calculator").isEmpty
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    func finish(_ code: Int32) {
        if let previous { _ = previous.activate(options: []) }
        let data = try! JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
        print(String(data: data, encoding: .utf8)!)
        fflush(stdout)
        exit(code)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
        results["timeout"] = true
        finish(2)
    }
    NSWorkspace.shared.openApplication(at: url, configuration: config) { running, error in
        DispatchQueue.main.async {
            if let error { results["openError"] = error.localizedDescription; finish(1); return }
            guard let running else { results["openError"] = "No running app returned"; finish(1); return }
            results["pid"] = running.processIdentifier
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                results["activeAfterOpen"] = running.isActive
                results["hideReturned"] = running.hide()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    results["hiddenAfterHide"] = running.isHidden
                    NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                            results["reopenError"] = error?.localizedDescription ?? ""
                            results["hiddenAfterReopen"] = running.isHidden
                            results["activeAfterReopen"] = running.isActive
                            let success = registration == noErr && results["unregisterStatus"] as? Int32 == noErr && results["activeAfterOpen"] as? Bool == true && results["hiddenAfterHide"] as? Bool == true && !running.isHidden && running.isActive && error == nil
                            results["passed"] = success
                            finish(success ? 0 : 1)
                        }
                    }
                }
            }
        }
    }
    app.run()
}

final class Delegate: NSObject, NSApplicationDelegate {
    let codes = DockMapping.keyCodes
    let labels = DockMapping.labels
    var snapshot = DockSnapshot(apps: [], source: "", error: nil)
    var refs: [EventHotKeyRef] = []
    var handler: EventHandlerRef?
    var gate = PressGate()
    var epoch = HotKeyEpoch()
    var downCount = 0
    var actionCount = 0
    var repeatCount = 0
    var releaseCount = 0
    var dockRevision = 0
    var events: [String] = []
    let metrics = NSTextField(labelWithString: "")
    var launching = Set<String>()
    var timer: Timer?
    var window: NSWindow!
    var statusItem: NSStatusItem!
    let text = NSTextView()
    let status = NSTextField(labelWithString: "")
    let modifier = NSPopUpButton()
    let enable = NSButton(checkboxWithTitle: "启用全局快捷键（先退出旧 Snap）", target: nil, action: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 520), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        let buildMode = Bundle.main.object(forInfoDictionaryKey: "DockKeysBuildMode") as? String ?? "unknown"
        window.title = "DockKeys · P0 · " + buildMode
        window.center()
        let main = NSMenu()
        let root = NSMenuItem(); let appMenu = NSMenu()
        appMenu.addItem(withTitle: "打开实验窗口", action: #selector(show), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "退出 DockKeys P0", action: #selector(quit), keyEquivalent: "q").target = self
        root.submenu = appMenu; main.addItem(root); NSApp.mainMenu = main
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 20),stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -20),stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 20),stack.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor, constant: -20)])
        stack.addArrangedSubview(NSTextField(labelWithString: "按快捷键显示应用；当前已在前台时再次按下则隐藏。"))
        modifier.addItems(withTitles: ["Option（实验推荐，避免与 Snap 冲突）", "Command（你的日常习惯）"])
        modifier.target = self; modifier.action = #selector(change)
        stack.addArrangedSubview(modifier)
        enable.target = self; enable.action = #selector(change); stack.addArrangedSubview(enable)
        let refresh = NSButton(title: "立即刷新 Dock", target: self, action: #selector(refreshDock)); stack.addArrangedSubview(refresh)
        stack.addArrangedSubview(status)
        stack.addArrangedSubview(metrics)
        let reset = NSButton(title: "清零测试计数", target: self, action: #selector(resetCounters))
        stack.addArrangedSubview(reset)
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.documentView = text
        text.isEditable = false; text.isSelectable = true; text.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        text.autoresizingMask = [.width]; text.isVerticallyResizable = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(scroll); scroll.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "DK P0"
        let menu = NSMenu()
        menu.addItem(withTitle: "打开实验窗口", action: #selector(show), keyEquivalent: "").target = self
        menu.addItem(withTitle: "退出 DockKeys P0", action: #selector(quit), keyEquivalent: "q").target = self
        statusItem.menu = menu
        var spec = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let event, let data else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<Delegate>.fromOpaque(data).takeUnretainedValue()
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard result == noErr else { return result }
            guard id.signature == 0x444B5030 else { return OSStatus(eventNotHandledErr) }
            let index = Int(id.id) - 1
            guard owner.codes.indices.contains(index) else { return OSStatus(eventNotHandledErr) }
            let key = owner.codes[index]
            if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
                owner.releaseCount += 1
                owner.gate.release(key)
            } else {
                guard owner.enable.state == .on, owner.epoch.acceptsPress(at: GetEventTime(event)) else { return noErr }
                owner.downCount += 1
                if owner.gate.press(key) {
                    owner.actionCount += 1
                    owner.toggle(index)
                } else { owner.repeatCount += 1 }
            }
            owner.render()
            return noErr
        }, spec.count, &spec, pointer, &handler)
        if installStatus != noErr {
            enable.isEnabled = false
            status.stringValue = "事件处理器安装失败：\(installStatus)"
        }
        refreshDock()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refreshDock() }
        show()
    }
    @objc func show() { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func change() { gate.reset(); register(); render() }
    @objc func resetCounters() { downCount = 0; actionCount = 0; repeatCount = 0; releaseCount = 0; events.removeAll(); render() }
    func record(_ message: String) {
        events.append(Date().formatted(date: .omitted, time: .standard) + " " + message)
        if events.count > 12 { events.removeFirst(events.count - 12) }
        status.stringValue = message
        render()
    }
    @objc func refreshDock() {
        let next = readDock()
        if next.apps != snapshot.apps || next.error != snapshot.error { snapshot = next; dockRevision += 1; register() }
        render()
    }
    func clear() { for ref in refs { UnregisterEventHotKey(ref) }; refs.removeAll() }
    func register() {
        epoch.advance(to: GetCurrentEventTime())
        clear()
        guard enable.state == .on else { status.stringValue = "快捷键已停用"; return }
        guard snapshot.error == nil else { status.stringValue = "Dock 读取失败，快捷键已停用"; return }
        var failures: [String] = []
        for index in 0..<min(codes.count, snapshot.apps.count) {
            var ref: EventHotKeyRef?
            let result = RegisterEventHotKey(codes[index], UInt32(modifier.indexOfSelectedItem == 0 ? optionKey : cmdKey), EventHotKeyID(signature: 0x444B5030, id: UInt32(index + 1)), GetApplicationEventTarget(), 0, &ref)
            if result == noErr, let ref { refs.append(ref) } else { failures.append("\(labels[index]): OSStatus \(result)") }
        }
        if !failures.isEmpty { clear(); enable.state = .off; status.stringValue = "注册失败，已释放全部快捷键：" + failures.joined(separator: ", ") }
        else { status.stringValue = "已注册 \(refs.count) 个全局快捷键" }
    }
    func render() {
        metrics.stringValue = "按下 \(downCount) · 动作 \(actionCount) · 抑制重复 \(repeatCount) · 释放 \(releaseCount) · Dock版本 \(dockRevision)"
        let prefix = modifier.indexOfSelectedItem == 0 ? "⌥" : "⌘"
        text.string = "来源：\(snapshot.source)\n每秒只读刷新；包含 Finder，排除临时运行项/最近项/文件夹。\n\n" + (snapshot.error.map { "读取失败（已停用绑定）：\($0)" } ?? snapshot.apps.enumerated().map { index, app in "\(index < labels.count ? prefix + labels[index] : "未分配")  →  \(app.name)" }.joined(separator: "\n")) + "\n\n最近实验事件（仅内存，退出清除）：\n" + events.joined(separator: "\n")
    }
    func toggle(_ index: Int) {
        guard snapshot.apps.indices.contains(index) else { return }
        let app = snapshot.apps[index]
        let url = URL(fileURLWithPath: app.path)
        guard let bundleID = Bundle(url: url)?.bundleIdentifier else { status.stringValue = "应用失效：\(app.name)"; return }
        if launching.contains(bundleID) { record("启动中，忽略重复操作：\(app.name)"); return }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            if ToggleDecision.shouldHide(isActive: running.isActive, hasVisibleWindow: visibleWindowCount(for: running.processIdentifier).map { $0 > 0 }) {
                _ = running.hide()
                record("正在隐藏 \(app.name)…")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.record(running.isHidden ? "已隐藏 \(app.name)" : "隐藏尚未确认：\(app.name)")
                }
                return
            }
        }
        launching.insert(bundleID)
        let config = NSWorkspace.OpenConfiguration(); config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { [weak self] running, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.launching.remove(bundleID)
                if let error { self.record("显示失败：\(error.localizedDescription)"); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.record("显示 \(app.name)：active=\(running?.isActive ?? false)，hidden=\(running?.isHidden ?? true)")
                }
            }
        }
    }
    func applicationWillTerminate(_ notification: Notification) { clear(); timer?.invalidate(); if let handler { RemoveEventHandler(handler) } }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
