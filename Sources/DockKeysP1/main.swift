import AppKit
import ServiceManagement
import UniformTypeIdentifiers
import DockKeysCore

final class FlippedDocumentView: NSView { override var isFlipped: Bool { true } }

final class ActionButton: NSButton {
    var perform: (() -> Void)?
    init(_ title: String, checked: Bool? = nil, perform: @escaping () -> Void) {
        super.init(frame: .zero); self.title = title; self.perform = perform
        if let checked { setButtonType(.switch); state = checked ? .on : .off }
        else { bezelStyle = .rounded }
        target = self; action = #selector(invoke)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    @objc private func invoke() { perform?() }
}

final class DockKeysApplication: NSObject, NSApplicationDelegate, NSTabViewDelegate {
    private var configuration = Configuration()
    private var onboardingVisible = !UserDefaults.standard.bool(forKey: "onboarding.completed")
    private var trialUntil: Date?
    private var runtimeConfiguration: Configuration {
        var value = configuration
        if trialUntil != nil { value.enabled = true }
        return value
    }
    private var apps: [ApplicationReference] = []
    private var dockError: String?
    private var lastSuccessfulSync: Date?
    private var loadError: String?
    private var runtimeFailure: String?
    private var issues: [Shortcut: String] = [:]
    private var center: HotKeyCenter?
    private let switcher = AppSwitcher()
    private var store: ConfigurationStore!
    private var timer: Timer?
    private var recording = false
    private var renderingTabs = false
    private var pollCount = 0
    private var window: NSWindow!
    private var statusItem: NSStatusItem?
    private let tabs = NSTabView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let sync = NSTextField(labelWithString: "")
    private var enabled: ActionButton!
    private var message = "请先查看映射，确认后启用。"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        store = ConfigurationStore(url: support.appendingPathComponent("DockKeys/configuration.json"))
        do { configuration = try store.load(); if configuration.enabled { message = "已恢复上次保存的快捷键设置。" } }
        catch { loadError = error.localizedDescription; message = "配置无法读取，已暂停。原文件保留，可在通用设置中备份并重置。" }
        do { center = try HotKeyCenter() }
        catch { message = error.localizedDescription }
        switcher.onResult = { [weak self] in self?.message = $0; self?.refreshStatus() }
        center?.onPress = { [weak self] in self?.switcher.toggle($0.application) }
        makeWindow(); makeMainMenu()
        readDockAndReconcile(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.readDockAndReconcile() }
        showSettings()
    }

    private func makeWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 650), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "DockKeys · 设置（开发版）"; window.minSize = NSSize(width: 720, height: 520); window.center()
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("DockKeysSettings")
        tabs.delegate = self
        let root = NSStackView(); root.orientation = .vertical; root.alignment = .leading; root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false; window.contentView!.addSubview(root)
        NSLayoutConstraint.activate([root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 20),root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -20),root.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 20),root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor, constant: -20)])
        let title = NSTextField(labelWithString: "按一下快捷键，打开或切换常用应用")
        title.font = .systemFont(ofSize: 22, weight: .semibold); root.addArrangedSubview(title)
        root.addArrangedSubview(NSTextField(labelWithString: "未运行时打开，后台时显示，已在前台且有可见窗口时再次按下则隐藏。"))
        enabled = ActionButton("启用快捷键（会接管已设置的组合键）", checked: false) { [weak self] in self?.toggleEnabled() }
        root.addArrangedSubview(enabled)
        status.setAccessibilityIdentifier("runtime.status"); root.addArrangedSubview(status)
        sync.font = .systemFont(ofSize: 11); sync.textColor = .secondaryLabelColor; root.addArrangedSubview(sync)
        tabs.translatesAutoresizingMaskIntoConstraints = false; root.addArrangedSubview(tabs)
        tabs.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        tabs.heightAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true
    }

    private func makeMainMenu() {
        let main = NSMenu(); let item = NSMenuItem(); let menu = NSMenu()
        menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "使用引导…", action: #selector(showOnboarding), keyEquivalent: "").target = self
        menu.addItem(withTitle: "暂停／恢复快捷键", action: #selector(toggleEnabled), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 DockKeys", action: #selector(quit), keyEquivalent: "q").target = self
        item.submenu = menu; main.addItem(item)
        let edit = NSMenuItem(); let editMenu = NSMenu(title: "编辑")
        for (title, action, key) in [("撤销", "undo:", "z"),("剪切", "cut:", "x"),("复制", "copy:", "c"),("粘贴", "paste:", "v"),("全选", "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        edit.submenu = editMenu; main.addItem(edit)
        let windowItem = NSMenuItem(); let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭设置窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu; main.addItem(windowItem)
        NSApp.mainMenu = main; NSApp.windowsMenu = windowMenu
    }

    @objc func showSettings() { readDockAndReconcile(force: true); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    @objc func quit() { center?.clear(); NSApp.terminate(nil) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showSettings(); return true }
    func applicationWillTerminate(_ notification: Notification) { center?.clear(); timer?.invalidate() }

    private func usablePlan(_ candidate: Configuration, previous: Configuration? = nil) throws -> ([PlannedBinding], [Shortcut: String]) {
        if candidate.enabled && candidate.automaticEnabled, let dockError { throw AppFailure(message: dockError) }
        let plan = try previous.map { try BindingPlanner.planTransition(from: $0, to: candidate, automaticApps: apps) } ?? BindingPlanner.plan(candidate, automaticApps: apps)
        var failures: [Shortcut: String] = [:]
        let usable = plan.filter { item in
            do { _ = try AppResolver.resolve(item.application); return true }
            catch { failures[item.shortcut] = error.localizedDescription; return false }
        }
        return (usable, failures)
    }

    private func commit(_ candidate: Configuration) {
        stopTrial()
        do {
            guard loadError == nil else { throw AppFailure(message: "原配置无法读取，请先备份并重置，避免覆盖原文件。") }
            guard let center else { throw AppFailure(message: "快捷键处理器不可用，请重新启动 DockKeys。") }
            let (plan, failures) = try usablePlan(candidate, previous: configuration)
            try center.replace(candidate.enabled && !recording ? plan : [], persist: { try self.store.save(candidate) })
            configuration = candidate; issues = failures; runtimeFailure = nil
            message = candidate.enabled ? "设置已保存。" : "快捷键已暂停，配置已保留。"
        } catch { message = error.localizedDescription }
        render()
    }

    private func reconcile() {
        guard !recording else { return }
        do {
            guard loadError == nil, let center else { return }
            guard runtimeConfiguration.enabled else { center.clear(); runtimeFailure = nil; return }
            let wasSuspended = runtimeFailure != nil
            var failures: [Shortcut: String] = [:]
            try center.reconcile {
                let result = try usablePlan(runtimeConfiguration)
                failures = result.1
                return result.0
            }
            issues = failures; runtimeFailure = nil
            if wasSuspended { message = "快捷键已按当前映射恢复。" }
        } catch {
            // An external Dock change must not keep the stale positional bindings alive.
            center?.clear(); runtimeFailure = error.localizedDescription
        }
    }

    private func readDockAndReconcile(force: Bool = false) {
        if let trialUntil, Date() >= trialUntil {
            stopTrial(); message = "试用已结束，快捷键已释放。可以启用或调整设置。"; render()
        }
        if trialUntil != nil { refreshStatus() }
        pollCount += 1
        let result = readFixedDock()
        if result.error == nil { lastSuccessfulSync = Date() }
        let last = lastSuccessfulSync.map { $0.formatted(date: .omitted, time: .standard) } ?? "尚无成功记录"
        sync.stringValue = result.error.map { "Dock 同步失败：\($0) · 上次成功：\(last)" } ?? "Dock 已读取 · \(last) · 仅固定应用"
        if force || result.apps != apps || result.error != dockError {
            if result.error == nil { apps = result.apps }
            dockError = result.error
            reconcile(); render()
        } else if pollCount % 5 == 0 && !recording && loadError == nil {
            if let (_, failures) = try? usablePlan(runtimeConfiguration), failures != issues { reconcile(); render() }
        }
    }

    @objc private func toggleEnabled() {
        if trialUntil != nil {
            stopTrial(); message = "试用已暂停，快捷键已释放。"; render(); return
        }
        if !configuration.enabled && !UserDefaults.standard.bool(forKey: "shortcuts.takeoverAcknowledged") {
            let alert = NSAlert()
            alert.messageText = "启用后，已设置的组合键会交给 DockKeys"
            alert.informativeText = "例如 Command+数字会影响浏览器切换标签页。可在设置中更换修饰键，或随时通过菜单栏暂停，释放这些组合键。"
            alert.addButton(withTitle: "启用快捷键"); alert.addButton(withTitle: "暂不启用")
            guard alert.runModal() == .alertFirstButtonReturn else { refreshStatus(); return }
        }
        var next = configuration
        next.enabled.toggle()
        commit(next)
        if configuration.enabled { UserDefaults.standard.set(true, forKey: "shortcuts.takeoverAcknowledged") }
    }

    private func refreshStatus() {
        let count = center?.count ?? 0
        enabled.state = runtimeConfiguration.enabled ? .on : .off
        if let runtimeFailure {
            status.stringValue = "已暂停全部快捷键：\(runtimeFailure) 解决后点击“立即刷新 Dock”重试。"
            updateMenuBar()
            return
        }
        if let trialUntil {
            status.stringValue = "试用中：\(count) 个快捷键，\(max(0, Int(ceil(trialUntil.timeIntervalSinceNow)))) 秒后自动暂停。\(message)"
            updateMenuBar(); return
        }
        status.stringValue = "\(count > 0 ? "运行中：\(count) 个快捷键" : "当前没有生效的快捷键")。\(message)"
        updateMenuBar()
    }

    private func updateMenuBar() {
        if !configuration.showMenuBarIcon {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem); self.statusItem = nil }
            return
        }
        if statusItem == nil { statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); statusItem?.button?.title = "DK" }
        let menu = NSMenu()
        menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: runtimeConfiguration.enabled ? "暂停快捷键" : "恢复快捷键", action: #selector(toggleEnabled), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 DockKeys", action: #selector(quit), keyEquivalent: "q").target = self
        statusItem?.menu = menu
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views); stack.orientation = .horizontal; stack.spacing = 10; stack.alignment = .centerY
        return stack
    }
    private func label(_ value: String) -> NSTextField { NSTextField(wrappingLabelWithString: value) }
    private func appLabel(_ app: ApplicationReference) -> NSView {
        let image = NSImageView(); image.image = NSWorkspace.shared.icon(forFile: app.path)
        image.widthAnchor.constraint(equalToConstant: 28).isActive = true; image.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return row([image, NSTextField(labelWithString: app.name)])
    }
    private func pane(_ views: [NSView]) -> NSScrollView {
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true
        let document = FlippedDocumentView(); document.translatesAutoresizingMaskIntoConstraints = false
        let stack = NSStackView(views: views); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 14; stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack); scroll.documentView = document
        NSLayoutConstraint.activate([document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor), stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 12),stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -12),stack.topAnchor.constraint(equalTo: document.topAnchor, constant: 14),stack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -14)])
        return scroll
    }

    private func render() {
        var selected = tabs.selectedTabViewItem?.identifier as? String ?? UserDefaults.standard.string(forKey: "selectedTab") ?? "automatic"
        if onboardingVisible && tabs.selectedTabViewItem == nil { selected = "onboarding" }
        else if !onboardingVisible && selected == "onboarding" { selected = "automatic" }
        renderingTabs = true
        defer { renderingTabs = false }
        for item in tabs.tabViewItems { tabs.removeTabViewItem(item) }
        if onboardingVisible { addTab("onboarding", "开始使用", onboardingPane()) }
        addTab("automatic", "按 Dock 顺序", automaticPane())
        addTab("manual", "自己指定", manualPane())
        addTab("general", "通用", generalPane())
        tabs.selectTabViewItem(withIdentifier: selected)
        refreshStatus()
    }
    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        if !renderingTabs, let id = tabViewItem?.identifier as? String, id != "onboarding" { UserDefaults.standard.set(id, forKey: "selectedTab") }
    }
    private func addTab(_ id: String, _ title: String, _ view: NSView) {
        let item = NSTabViewItem(identifier: id); item.label = title; item.view = view; tabs.addTabViewItem(item)
    }

    @objc private func showOnboarding() {
        onboardingVisible = true
        showSettings(); render()
        tabs.selectTabViewItem(withIdentifier: "onboarding")
    }

    private func finishOnboarding() {
        stopTrial()
        UserDefaults.standard.set(true, forKey: "onboarding.completed")
        onboardingVisible = false
        render()
    }

    private func stopTrial() {
        guard trialUntil != nil else { return }
        trialUntil = nil
        center?.clear()
        runtimeFailure = nil
        message = "试用已暂停，快捷键已释放。"
    }

    private func startTrial() {
        guard !configuration.enabled, !recording, loadError == nil, let center else { return }
        do {
            var candidate = configuration; candidate.enabled = true
            let (plan, failures) = try usablePlan(candidate)
            guard !plan.isEmpty else { throw AppFailure(message: "还没有可试用的快捷键，请先在设置中添加或启用一个绑定。") }
            try center.replace(plan)
            issues = failures; runtimeFailure = nil
            trialUntil = Date().addingTimeInterval(30)
            message = "请按下预览中的组合键；再次按下可隐藏前台应用。"
        } catch { message = error.localizedDescription }
        render()
    }

    private func onboardingPane() -> NSView {
        let title = label("试试你的快捷键")
        title.font = .systemFont(ofSize: 19, weight: .semibold)
        var views: [NSView] = [title,
            label("未运行时打开，后台时显示，前台有可见窗口时再按则隐藏。"),
            label("首键是键盘上数字 1 左侧的物理按键，随后为 1～0；键帽字符随键盘布局而变。"),
            label("下面来自你当前的实际绑定；Dock 顺序变化后会同步更新。")]
        do {
            var preview = configuration; preview.enabled = true
            let (plan, failures) = try usablePlan(preview)
            if !failures.isEmpty { views.append(label("部分应用暂时无法访问，下面只展示可用绑定。可跳过引导，在设置中重新选择失效应用。")) }
            if plan.isEmpty { views.append(label("暂无映射。可以先跳过引导，在“按 Dock 顺序”或“自己指定”中设置。")) }
            for item in plan.prefix(3) {
                let key = NSTextField(labelWithString: KeyLabels.text(item.shortcut))
                key.font = .monospacedSystemFont(ofSize: 16, weight: .medium)
                key.widthAnchor.constraint(equalToConstant: 90).isActive = true
                views.append(row([key, label("→"), appLabel(item.application)]))
            }
        } catch { views.append(label(error.localizedDescription)) }
        if let dockError { views.append(label("当前无法读取 Dock，自动映射不可试用。\(dockError)")) }
        views.append(label("启用或试用期间，已设置的组合键会由 DockKeys 接管，可能影响浏览器标签页等操作。可更换修饰键，也可用上方开关或菜单栏随时暂停。"))
        let trial = ActionButton(trialUntil == nil ? "试用 30 秒（自动暂停）" : "立即停止试用") { [weak self] in
            guard let self else { return }
            if self.trialUntil != nil {
                self.stopTrial(); self.message = "试用已暂停，快捷键已释放。"; self.render()
            } else { self.startTrial() }
        }
        trial.setAccessibilityIdentifier("onboarding.trial")
        trial.isEnabled = !configuration.enabled && loadError == nil
        if configuration.enabled { views.append(label("快捷键已启用。可以直接按预览中的键试用，或用上方开关暂停。")) }
        let enable = ActionButton(configuration.enabled ? "完成引导" : "启用并完成引导") { [weak self] in
            guard let self else { return }
            self.stopTrial()
            if !self.configuration.enabled { self.toggleEnabled() }
            if self.configuration.enabled { self.finishOnboarding() }
        }
        enable.setAccessibilityIdentifier("onboarding.enable")
        let skip = ActionButton("跳过，先看设置") { [weak self] in self?.finishOnboarding() }
        skip.setAccessibilityIdentifier("onboarding.skip")
        views.append(row([trial, enable, skip]))
        views.append(label("跳过不会启用快捷键。以后可从通用设置或应用菜单再次打开引导。"))
        return pane(views)
    }

    private func automaticPane() -> NSView {
        var views: [NSView] = []
        views.append(ActionButton("使用 Dock 自动映射", checked: configuration.automaticEnabled) { [weak self] in
            guard let self else { return }; var next = self.configuration; next.automaticEnabled.toggle(); self.commit(next)
        })
        views.append(label("编号跟随固定 Dock 应用；首键是数字 1 左侧键，再接 1～0。不会把某个按键固定保留给 Finder。"))
        let options: [(String, UInt32)] = [("Command ⌘",Shortcut.command),("Option ⌥",Shortcut.option),("Control ⌃",Shortcut.control),("Shift ⇧",Shortcut.shift)]
        let controls = options.map { title, flag in ActionButton(title, checked: configuration.automaticModifiers & flag != 0) { [weak self] in
            guard let self else { return }; var next = self.configuration; next.automaticModifiers ^= flag; self.commit(next)
        } }
        views.append(row(controls))
        views.append(label("Command+数字可能覆盖浏览器切换标签页等操作。可更换修饰键或随时暂停；无法检测所有其他软件内部的快捷键。"))
        views.append(ActionButton("立即刷新 Dock") { [weak self] in self?.readDockAndReconcile(force: true) })
        if let dockError { views.append(label("读取失败，以下仅显示上次列表：\(dockError)")) }
        for (position, app) in apps.enumerated() {
            if position >= DockMapping.keyCodes.count { views.append(row([appLabel(app), label("未分配：超过 11 个位置")])); continue }
            let shortcut = Shortcut(keyCode: DockMapping.keyCodes[position], modifiers: configuration.automaticModifiers)
            let active = !configuration.disabledPositions.contains(position)
            let toggle = ActionButton("第 \(position + 1) 项", checked: active) { [weak self] in
                guard let self else { return }; var next = self.configuration
                if active { next.disabledPositions.insert(position) } else { next.disabledPositions.remove(position) }
                self.commit(next)
            }
            let failure = issues[shortcut].map { " · \($0)" } ?? ""
            views.append(row([toggle, appLabel(app), label(KeyLabels.text(shortcut) + failure)]))
        }
        if apps.isEmpty { views.append(label("尚未获得 Dock 应用。手动模式仍可在关闭自动映射后使用。")) }
        return pane(views)
    }

    private func manualPane() -> NSView {
        let add = ActionButton("添加应用…") { [weak self] in self?.chooseApplication(editing: nil) }
        add.setAccessibilityIdentifier("manual.add")
        var views: [NSView] = [label("选择应用，再录入快捷键。与已有条目同键时会拒绝保存，不会静默覆盖。"),add]
        if configuration.manual.isEmpty { views.append(label("还没有手动绑定。点击“添加应用”，设置你的第一个快捷键。")) }
        for entry in configuration.manual {
            let toggle = ActionButton("启用", checked: entry.enabled) { [weak self] in
                guard let self else { return }; var next = self.configuration
                if let index = next.manual.firstIndex(where: { $0.id == entry.id }) { next.manual[index].enabled.toggle() }
                self.commit(next)
            }
            let edit = ActionButton("改快捷键…") { [weak self] in self?.record(entry.application, editing: entry.id, initial: entry.shortcut) }
            let choose = ActionButton("更换应用…") { [weak self] in self?.chooseApplication(editing: entry.id) }
            let remove = ActionButton("移除") { [weak self] in
                guard let self else { return }; var next = self.configuration; next.manual.removeAll { $0.id == entry.id }; self.commit(next)
            }
            var note = ""
            do { _ = try AppResolver.resolve(entry.application) } catch { note = error.localizedDescription }
            views.append(row([toggle,appLabel(entry.application),label(KeyLabels.text(entry.shortcut)),edit,choose,remove]))
            if !note.isEmpty { views.append(label(note)) }
        }
        return pane(views)
    }

    private func generalPane() -> NSView {
        let service = SMAppService.mainApp
        let login = ActionButton("登录时启动", checked: service.status == .enabled || service.status == .requiresApproval) { [weak self] in
            guard let self else { return }
            do {
                if service.status == .enabled || service.status == .requiresApproval { try service.unregister() } else { try service.register() }
                self.message = service.status == .requiresApproval ? "请在系统设置的登录项中批准 DockKeys。" : "已更新登录启动状态。"
            } catch { self.message = "登录启动未生效：\(error.localizedDescription)" }
            self.render()
        }
        let icon = ActionButton("显示菜单栏图标", checked: configuration.showMenuBarIcon) { [weak self] in
            guard let self else { return }; var next = self.configuration; next.showMenuBarIcon.toggle(); self.commit(next)
        }
        var views: [NSView] = [ActionButton("再次查看使用引导…") { [weak self] in self?.showOnboarding() }, login, label(service.status == .requiresApproval ? "登录启动：等待系统批准" : "登录启动状态由系统管理"), ActionButton("打开系统登录项设置") { SMAppService.openSystemSettingsLoginItems() }, icon, label("关闭图标后，重新打开 DockKeys 即可回到设置；关闭设置窗口会继续在后台运行。"),label("Apple Silicon · macOS 15.2 起开发 · 当前已验证 macOS 27.2"), label("设置仅存本机，无账户、云同步或应用使用历史采集。")]
        if let loadError { views.append(label("配置读取错误：\(loadError)")) }
        views.append(ActionButton("备份配置并恢复默认…") { [weak self] in self?.resetConfiguration() })
        return pane(views)
    }

    private func chooseApplication(editing id: UUID?) {
        stopTrial()
        recording = true; center?.clear(); refreshStatus()
        defer { recording = false; readDockAndReconcile(force: true) }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.applicationBundle]; panel.allowsMultipleSelection = false
        panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let bundleID = ApplicationIdentity.bundleIdentifier(at: url) else { message = "请选择具有有效身份的 Mac 应用。"; refreshStatus(); return }
        do {
            let bookmark = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil)
            let app = ApplicationReference(bundleID: bundleID, path: url.path, name: url.deletingPathExtension().lastPathComponent, bookmark: bookmark)
            if let id, let entry = configuration.manual.first(where: { $0.id == id }) {
                var next = configuration
                if let index = next.manual.firstIndex(where: { $0.id == id }) { next.manual[index].application = app }
                commit(next)
                _ = entry
            } else { record(app, editing: nil, initial: nil) }
        } catch { message = "无法保存应用访问授权：\(error.localizedDescription)"; refreshStatus() }
    }

    private func record(_ app: ApplicationReference, editing id: UUID?, initial: Shortcut?) {
        stopTrial()
        recording = true; center?.clear(); refreshStatus()
        let alert = NSAlert(); alert.messageText = "为 \(app.name) 设置快捷键"
        alert.informativeText = "按下包含 Command、Option、Control 或 Shift 的组合键。录入期间已暂时释放全局快捷键；Esc 取消。"
        alert.addButton(withTitle: "保存"); alert.addButton(withTitle: "取消"); alert.buttons[1].keyEquivalent = "\u{1b}"
        let field = NSTextField(labelWithString: initial.map(KeyLabels.text) ?? "等待按键…"); field.font = .monospacedSystemFont(ofSize: 24, weight: .medium)
        field.frame = NSRect(x: 0, y: 0, width: 400, height: 45); alert.accessoryView = field
        var captured = initial
        alert.buttons[0].isEnabled = captured != nil
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard NSApp.keyWindow === alert.window else { return event }
            let modifiers = KeyLabels.modifiers(event.modifierFlags)
            if event.keyCode == 53 || (modifiers == 0 && [36,48,76].contains(event.keyCode)) { return event }
            let key = Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers)
            guard key.isValid, !key.isReservedByDockKeys else {
                field.stringValue = "此组合不可用，请换一个"; captured = nil; alert.buttons[0].isEnabled = false; return nil
            }
            captured = key; field.stringValue = KeyLabels.text(key); alert.buttons[0].isEnabled = true
            return nil
        }
        let response = alert.runModal()
        if let monitor { NSEvent.removeMonitor(monitor) }
        recording = false
        let nextDock = readFixedDock(); if nextDock.error == nil { apps = nextDock.apps }; dockError = nextDock.error
        if response == .alertFirstButtonReturn, let key = captured {
            var next = configuration
            if let id, let index = next.manual.firstIndex(where: { $0.id == id }) { next.manual[index].shortcut = key }
            else { next.manual.append(ManualBinding(application: app, shortcut: key)) }
            commit(next)
            // Failed saves must also restore registrations suspended for recording.
            reconcile(); render()
        } else { reconcile(); render() }
    }

    private func resetConfiguration() {
        let alert = NSAlert(); alert.messageText = "备份配置并恢复默认？"
        alert.informativeText = "原配置会保留为备份。快捷键将暂停，手动列表清空；系统登录启动设置不会被自动改变。"
        alert.addButton(withTitle: "备份并恢复"); alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do { try store.backupAndReset(); configuration = Configuration(); loadError = nil; message = "已备份并恢复默认。"; reconcile(); render() }
        catch { message = error.localizedDescription; refreshStatus() }
    }
}

let application = NSApplication.shared
let delegate = DockKeysApplication()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
