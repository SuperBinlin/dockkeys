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
        events.append(Date().formatted(date: .omitted, time: .standard) …18726 tokens truncated…复尚未全部实测。
- macOS 13 仍仅是原型编译下限，不是正式兼容声明。最低支持系统与临时例外分发取舍需要在 P1 开始前明确。
- 11 项自动测试、签名校验及用户本机操作不能证明零缺陷或代替发布验收。

## 阶段出口

核心假设（Apple Silicon 原生、真实热键、Dock 映射、显示/隐藏和基本窗口场景）已在本机成立，可开展 P1 范围与技术决策确认。P0 不再因已通过场景重复要求用户测试。

P1 入口待决策：最低系统版本；自动列表仅固定应用的范围；自动/手动同键冲突处理；默认启用策略；是否接受只读偏好临时例外的审核风险。上述为产品/分发选择，不是待修复代码缺陷。

当前未 commit、push、创建 PR、提交商店或公开发布。未自动进入 P1 实现。

## 详细证据

- [验证历史](validation-report.md)
- [第二轮清单与用户确认](followup-checklist.md)
- [运行说明](runbook.md)

本机原始 JSON 留在 .build/evidence/，不默认提交。
