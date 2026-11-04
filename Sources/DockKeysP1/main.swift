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
    private var quickStart = QuickStartGuide()
    private var apps: [ApplicationReference] = []
    private var dockError: String?
    private var lastSuccessfulSync: Date?
    private var loadError: String?
    private var runtimeFailure: String?
    private var runtimePauseReason: RuntimePauseReason?
    private var serviceError: String?
    private var selectedManualID: UUID?
    private var rejectedConflicts: [BindingConflict] = []
    private var hasEnabledBefore = UserDefaults.standard.bool(forKey: "shortcuts.hasBeenEnabled") || UserDefaults.standard.bool(forKey: "shortcuts.takeoverAcknowledged")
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
    private var toggleMenuItem: NSMenuItem?
    private let tabs = NSTabView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let sync = NSTextField(labelWithString: "")
    private var enabled: NSSwitch!
    private var generalButton: ActionButton!
    private let feedback = NSTextField(wrappingLabelWithString: "")
    private var recovery: ActionButton!
    private var navigation: NSSegmentedControl!
    private var message = "请先查看映射，确认后启用。"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        store = ConfigurationStore(url: support.appendingPathComponent("DockKeys/configuration.json"))
        do { configuration = try store.load(); if configuration.enabled { message = "已恢复上次保存的快捷键设置。" } }
        catch { loadError = error.localizedDescription; message = "配置无法读取，已暂停。原文件保留，可在通用设置中备份并重置。" }
        if configuration.enabled { hasEnabledBefore = true; UserDefaults.standard.set(true, forKey: "shortcuts.hasBeenEnabled") }
        else if hasEnabledBefore && loadError == nil { message = "快捷键已暂停，设置已保留。打开右上角开关即可恢复。" }
        do { center = try HotKeyCenter() }
        catch { serviceError = error.localizedDescription; message = error.localizedDescription }
        switcher.onResult = { [weak self] in self?.message = $0; self?.refreshStatus() }
        center?.onPress = { [weak self] binding in
            guard let self else { return }
            let attempt = self.onboardingVisible ? self.quickStart.attempt(for: binding) : nil
            self.switcher.toggle(binding.application) { [weak self] outcome in
                guard let self, self.onboardingVisible, let attempt else { return }
                self.quickStart.receive(outcome, for: attempt)
                if self.quickStart.stage == .completed { self.finishOnboarding() }
                else { self.render() }
            }
        }
        NSApp.applicationIconImage = DockKeysBrand.image(size: 512)
        makeWindow(); makeMainMenu()
        readDockAndReconcile(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.readDockAndReconcile() }
        showSettings()
    }

    private func makeWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 790), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "DockKeys"; window.minSize = NSSize(width: 740, height: 700); window.center()
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("DockKeysSettingsVisual")
        window.backgroundColor = .windowBackgroundColor
        tabs.delegate = self; tabs.tabViewType = .noTabsNoBorder
        tabs.setContentHuggingPriority(.init(1), for: .vertical)
        navigation = SettingsNavigationControl(labels: ["自动映射", "手动绑定"], trackingMode: .selectOne, target: self, action: #selector(changePage))
        navigation.segmentStyle = .rounded
        navigation.focusRingType = .none
        navigation.setContentHuggingPriority(.required, for: .horizontal)
        navigation.setContentCompressionResistancePriority(.required, for: .horizontal)
        navigation.setAccessibilityIdentifier("settings.navigation")
        let logo = NSImageView(image: DockKeysBrand.image(size: 64))
        logo.widthAnchor.constraint(equalToConstant: 54).isActive = true; logo.heightAnchor.constraint(equalToConstant: 54).isActive = true
        logo.setAccessibilityLabel("DockKeys 标志")
        let brand = SettingsUI.horizontal([logo, SettingsUI.vertical([SettingsUI.text("DockKeys", size: 24, weight: .bold), SettingsUI.text("用快捷键打开或隐藏应用", size: 11, secondary: true)], spacing: 4)], spacing: 12)
        status.font = .systemFont(ofSize: 11, weight: .medium)
        status.setAccessibilityIdentifier("runtime.status")
        enabled = NSSwitch(); enabled.target = self; enabled.action = #selector(toggleEnabled)
        enabled.setAccessibilityIdentifier("runtime.toggle"); enabled.setAccessibilityLabel("启用全局快捷键")
        let running = SettingsUI.vertical([SettingsUI.horizontal([SettingsUI.spacer(), SettingsUI.text("快捷键", size: 12), enabled]), status], spacing: 5)
        running.widthAnchor.constraint(equalToConstant: 168).isActive = true
        generalButton = ActionButton("") { [weak self] in self?.showGeneralSettings() }
        generalButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "通用设置")
        generalButton.isBordered = false; generalButton.toolTip = "通用设置"; generalButton.setAccessibilityIdentifier("settings.general")
        generalButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
        let header = SettingsUI.horizontal([brand, SettingsUI.spacer(), running, generalButton], spacing: 16)
        let navigationRow = NSView()
        navigation.translatesAutoresizingMaskIntoConstraints = false; navigationRow.addSubview(navigation)
        NSLayoutConstraint.activate([navigation.centerXAnchor.constraint(equalTo: navigationRow.centerXAnchor),
            navigation.topAnchor.constraint(equalTo: navigationRow.topAnchor),
            navigation.bottomAnchor.constraint(equalTo: navigationRow.bottomAnchor)])
        navigationRow.setContentHuggingPriority(.required, for: .vertical)
        feedback.font = .systemFont(ofSize: 11); feedback.textColor = .secondaryLabelColor
        feedback.setAccessibilityIdentifier("runtime.feedback"); feedback.maximumNumberOfLines = 3
        recovery = ActionButton("查看冲突") { [weak self] in self?.showConflictBindings() }
        recovery.setAccessibilityIdentifier("runtime.recovery"); recovery.isHidden = true
        recovery.setContentHuggingPriority(.required, for: .horizontal)
        recovery.setContentCompressionResistancePriority(.required, for: .horizontal)
        let feedbackRow = SettingsUI.horizontal([feedback, recovery])
        let root = SettingsUI.vertical([header, navigationRow, tabs, SettingsUI.separator(), feedbackRow], spacing: 14)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 28),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -28),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 18),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor, constant: -18),
            tabs.heightAnchor.constraint(greaterThanOrEqualToConstant: 340)
        ])
        window.initialFirstResponder = navigation
    }

    @objc private func changePage() {
        let identifiers = ["automatic", "manual"]
        guard identifiers.indices.contains(navigation.selectedSegment) else { return }
        tabs.selectTabViewItem(withIdentifier: identifiers[navigation.selectedSegment])
    }
    private func updateNavigation() {
        let selected = tabs.selectedTabViewItem?.identifier as? String
        navigation.selectedSegment = ["automatic", "manual"].firstIndex { $0 == selected } ?? -1
        generalButton.contentTintColor = selected == "general" ? .controlAccentColor : .secondaryLabelColor
    }

    private func makeMainMenu() {
        let main = NSMenu(); let item = NSMenuItem(); let menu = NSMenu()
        menu.addItem(withTitle: "设置…", action: #selector(showGeneralSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "使用引导…", action: #selector(showOnboarding), keyEquivalent: "").target = self
        let toggle = menu.addItem(withTitle: "启用快捷键", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self; toggleMenuItem = toggle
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

    @objc private func showGeneralSettings() {
        tabs.selectTabViewItem(withIdentifier: "general"); showSettings(); updateNavigation()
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
        rejectedConflicts = []
        do {
            guard loadError == nil else { throw AppFailure(message: "原配置无法读取，请先备份并重置，避免覆盖原文件。") }
            guard let center else { throw AppFailure(message: "快捷键处理器不可用，请重新启动 DockKeys。") }
            let (plan, failures) = try usablePlan(candidate, previous: configuration)
            try center.replace(candidate.enabled && !recording ? plan : [], persist: { try self.store.save(candidate) })
            configuration = candidate; issues = failures; runtimeFailure = nil; runtimePauseReason = nil
            if candidate.enabled { hasEnabledBefore = true; UserDefaults.standard.set(true, forKey: "shortcuts.hasBeenEnabled") }
            message = candidate.enabled ? "设置已保存。" : (hasEnabledBefore ? "快捷键已暂停，设置已保留。" : "设置已保存，启用快捷键后即可使用。")
        } catch {
            message = error.localizedDescription
            if let error = error as? ConfigurationError, case .conflict = error {
                rejectedConflicts = BindingConflictLocator.conflicts(in: candidate, automaticApps: apps)
            }
        }
        render()
    }

    private func reconcile() {
        guard !recording else { return }
        do {
            guard loadError == nil, let center else { return }
            guard configuration.enabled else { center.clear(); runtimeFailure = nil; runtimePauseReason = nil; return }
            let wasSuspended = runtimeFailure != nil
            var failures: [Shortcut: String] = [:]
            try center.reconcile {
                let result = try usablePlan(configuration)
                failures = result.1
                return result.0
            }
            issues = failures; runtimeFailure = nil; runtimePauseReason = nil
            if wasSuspended { message = "快捷键已按当前映射恢复。" }
        } catch {
            // An external Dock change must not keep the stale positional bindings alive.
            center?.clear(); runtimeFailure = error.localizedDescription
            if let error = error as? ConfigurationError, case .conflict = error { runtimePauseReason = .conflict }
            else if configuration.automaticEnabled && dockError != nil { runtimePauseReason = .dockUnavailable }
            else { runtimePauseReason = .shortcutsUnavailable }
        }
    }

    private func readDockAndReconcile(force: Bool = false) {
        pollCount += 1
        let result = readFixedDock()
        if result.error == nil { lastSuccessfulSync = Date() }
        let last = lastSuccessfulSync.map { $0.formatted(date: .omitted, time: .standard) } ?? "尚无成功记录"
        sync.stringValue = result.error.map { "Dock 同步失败：\($0) · 上次成功：\(last)" } ?? "Dock 已读取 · \(last) · 仅固定应用"
        if force || result.apps != apps || result.error != dockError {
            if result.apps != apps || result.error != dockError {
                if !rejectedConflicts.isEmpty { message = "Dock 状态已变化，上次修改未保存。" }
                rejectedConflicts = []
            }
            if result.error == nil { apps = result.apps }
            dockError = result.error
            reconcile(); render()
        } else if pollCount % 5 == 0 && !recording && loadError == nil {
            if let (_, failures) = try? usablePlan(configuration), failures != issues { reconcile(); render() }
        }
    }

    @objc private func toggleEnabled() {
        if !configuration.enabled && !UserDefaults.standard.bool(forKey: "shortcuts.takeoverAcknowledged") {
            let alert = NSAlert(); alert.messageText = "启用 DockKeys 快捷键？"
            alert.informativeText = "已设置的组合键会由 DockKeys 接管，可能影响浏览器标签页等操作。你可以更换修饰键，或随时在窗口上方和菜单栏暂停。"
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
        enabled.state = configuration.enabled ? .on : .off
        status.textColor = .labelColor
        feedback.textColor = .secondaryLabelColor
        let state = RuntimeStatus.resolve(configurationLoaded: loadError == nil, serviceAvailable: center != nil,
            recording: recording, enabled: configuration.enabled, hasEnabledBefore: hasEnabledBefore, pauseReason: runtimePauseReason,
            activeCount: count, unavailableCount: issues.count)
        switch state {
        case .configurationUnavailable:
            status.stringValue = "● 配置需要修复"; status.textColor = .systemOrange
            feedback.stringValue = "配置读取失败：\(loadError ?? "") 请到通用设置备份并恢复。"
        case .serviceUnavailable:
            status.stringValue = "● 快捷键服务不可用"; status.textColor = .systemOrange
            feedback.stringValue = "\(serviceError ?? "无法初始化快捷键服务。") 请退出后重新打开 DockKeys。"
        case .recording:
            status.stringValue = "● 正在设置快捷键"
            feedback.stringValue = "已临时释放组合键，完成或取消后恢复。"
        case .notEnabled:
            status.stringValue = "● 尚未启用"; feedback.stringValue = message
        case .paused:
            status.stringValue = "● 已暂停"; feedback.stringValue = message
        case .suspended(let reason):
            switch reason {
            case .conflict: status.stringValue = "● 快捷键冲突，已暂停"
            case .dockUnavailable: status.stringValue = "● Dock 同步失败，已暂停"
            case .shortcutsUnavailable: status.stringValue = "● 快捷键异常，已暂停"
            }
            status.textColor = .systemOrange; feedback.textColor = .systemOrange
            feedback.stringValue = "\(runtimeFailure ?? "")"
        case .running(let count):
            status.stringValue = "● 运行中 · \(count) 个快捷键"; status.textColor = .systemGreen
            feedback.stringValue = message
        case .partiallyAvailable(let active, let unavailable):
            status.stringValue = "● \(unavailable) 个应用不可用"; status.textColor = .systemOrange
            feedback.stringValue = "其余 \(active) 个快捷键仍在运行。请检查橙色标记的应用，或在手动绑定中更换目标。\(message)"
        case .applicationsUnavailable(let count):
            status.stringValue = "● \(count) 个应用不可用"; status.textColor = .systemOrange
            feedback.stringValue = "当前没有可用快捷键。请检查橙色标记的应用，或在手动绑定中更换目标。"
        case .noBindings:
            status.stringValue = "● 没有启用的绑定"
            feedback.stringValue = "启用 Dock 自动映射，或在手动绑定中添加并启用应用。"
        }
        recovery.isHidden = true
        if !currentConflicts.isEmpty {
            recovery.title = "查看冲突"; recovery.isHidden = false
            recovery.perform = { [weak self] in self?.showConflictBindings() }
        } else if loadError != nil {
            recovery.title = "修复配置"; recovery.isHidden = false
            recovery.perform = { [weak self] in self?.showGeneralSettings() }
        } else if runtimePauseReason != nil {
            recovery.title = "重试"; recovery.isHidden = false
            recovery.perform = { [weak self] in self?.readDockAndReconcile(force: true) }
        }
        updateMenuBar()
    }

    private var currentConflicts: [BindingConflict] {
        let actual = BindingConflictLocator.conflicts(in: configuration, automaticApps: apps)
        return actual.isEmpty ? rejectedConflicts : actual
    }

    private func showConflictBindings(preferAutomatic: Bool = false) {
        let conflicts = currentConflicts
        let ids = Set(conflicts.flatMap(\.manualIDs))
        let manual = configuration.manual.first { ids.contains($0.id) }
        let position = conflicts.flatMap(\.automaticPositions).first
        let showAutomatic = position != nil && (preferAutomatic || manual == nil)
        if !showAutomatic { selectedManualID = manual?.id }
        tabs.selectTabViewItem(withIdentifier: showAutomatic ? "automatic" : "manual")
        render(); window.layoutIfNeeded()
        if showAutomatic, let position,
           let view = SettingsUI.findView(withIdentifier: "dock.position.\(position)", in: window.contentView!) {
            _ = view.scrollToVisible(view.bounds); window.makeFirstResponder(view)
        } else if let list = SettingsUI.findView(withIdentifier: "manual.list", in: window.contentView!) as? ManualBindingsList {
            list.revealSelection()
        }
    }

    private func conflictNotice(automatic: Bool) -> NSView? {
        let conflicts = currentConflicts
        guard !conflicts.isEmpty else { return nil }
        let actual = BindingConflictLocator.conflicts(in: configuration, automaticApps: apps)
        let prefix = actual.isEmpty ? "修改未保存，原有设置已保留。\n" : "以下绑定使用了相同快捷键，请修改或停用其中一项。\n"
        let text = SettingsUI.text(prefix + conflicts.map { KeyLabels.text($0.shortcut) + "：" + $0.owners.joined(separator: "、") }.joined(separator: "\n"), size: 12)
        text.textColor = .systemOrange; text.setAccessibilityIdentifier("conflict.details")
        var views: [NSView] = [text]
        if automatic && conflicts.contains(where: { !$0.manualIDs.isEmpty }) {
            views.append(SettingsUI.horizontal([ActionButton("查看手动绑定") { [weak self] in self?.showConflictBindings() }, SettingsUI.spacer()]))
        } else if !automatic && conflicts.contains(where: { !$0.automaticPositions.isEmpty }) {
            views.append(SettingsUI.horizontal([ActionButton("查看 Dock 位置") { [weak self] in self?.showConflictBindings(preferAutomatic: true) }, SettingsUI.spacer()]))
        }
        return SettingsUI.group(views)
    }

    private func updateMenuBar() {
        let toggleTitle = configuration.enabled ? "暂停快捷键" : (hasEnabledBefore ? "恢复快捷键" : "启用快捷键")
        toggleMenuItem?.title = toggleTitle
        if !configuration.showMenuBarIcon {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem); self.statusItem = nil }
            return
        }
        if statusItem == nil { statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); statusItem?.button?.title = "DK" }
        let menu = NSMenu()
        menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "使用引导…", action: #selector(showOnboarding), keyEquivalent: "").target = self
        menu.addItem(withTitle: toggleTitle, action: #selector(toggleEnabled), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 DockKeys", action: #selector(quit), keyEquivalent: "q").target = self
        statusItem?.menu = menu
    }

    private func pane(_ views: [NSView]) -> NSScrollView {
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.borderType = .noBorder
        let document = FlippedDocumentView(); document.translatesAutoresizingMaskIntoConstraints = false
        let stack = SettingsUI.vertical(views, spacing: 16); stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack); scroll.documentView = document
        NSLayoutConstraint.activate([document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor), stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 0),stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: 0),stack.topAnchor.constraint(equalTo: document.topAnchor, constant: 8),stack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -16)])
        return scroll
    }

    private func render() {
        let focusID = (window.firstResponder as? NSView)?.accessibilityIdentifier()
        var selected = tabs.selectedTabViewItem?.identifier as? String ?? UserDefaults.standard.string(forKey: "selectedTab") ?? "automatic"
        if onboardingVisible && tabs.selectedTabViewItem == nil { selected = configuration.automaticEnabled ? "automatic" : "manual" }
        if selected == "onboarding" { selected = "automatic" }
        renderingTabs = true
        defer { renderingTabs = false }
        for item in tabs.tabViewItems { tabs.removeTabViewItem(item) }
        addTab("automatic", "按 Dock 顺序", automaticPane())
        addTab("manual", "自己指定", manualPane())
        addTab("general", "通用", generalPane())
        tabs.selectTabViewItem(withIdentifier: selected)
        updateNavigation(); refreshStatus()
        if let focusID, let replacement = SettingsUI.findView(withIdentifier: focusID, in: window.contentView!) {
            window.makeFirstResponder(replacement)
        }
    }
    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        if !renderingTabs, let id = tabViewItem?.identifier as? String {
            if id != "onboarding" { UserDefaults.standard.set(id, forKey: "selectedTab") }
            updateNavigation()
        }
    }
    private func addTab(_ id: String, _ title: String, _ view: NSView) {
        let item = NSTabViewItem(identifier: id); item.label = title; item.view = view; tabs.addTabViewItem(item)
    }

    @objc private func showOnboarding() {
        onboardingVisible = true
        quickStart.restart()
        readDockAndReconcile(force: true)
        tabs.selectTabViewItem(withIdentifier: configuration.automaticEnabled ? "automatic" : "manual")
        showSettings()
        window.makeFirstResponder(navigation)
    }

    private func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: "onboarding.completed")
        onboardingVisible = false
        render()
    }

    private func quickStartHint() -> NSView? {
        guard onboardingVisible else { quickStart.updateTarget(nil); return nil }
        var preview = configuration; preview.enabled = true
        let target = loadError == nil && center != nil ? (try? usablePlan(preview).0.first) : nil
        let live = target.map { center?.transaction.bindings[$0.shortcut] == $0 } ?? false
        quickStart.updateTarget(live && !recording ? target : nil)
        let title: String
        let detail: String
        if let target {
            title = live ? (quickStart.stage == .hide ? "再按一次，隐藏 \(target.application.name)" : "按下快捷键，打开 \(target.application.name)") : (configuration.enabled ? "恢复快捷键后，即可打开应用" : "启用快捷键，即可打开应用")
            detail = live || !configuration.enabled ? (quickStart.stage == .hide ? "应用在前台时，同一快捷键可将它隐藏。" : "应用显示后，再按同一快捷键即可隐藏。") : "请先处理窗口底部提示的问题，再刷新映射。"
        } else {
            title = "先设置一个可用的快捷键"
            detail = "启用 Dock 自动映射，或添加手动绑定。详情见窗口底部提示。"
        }
        let heading = SettingsUI.text(title, size: 14, weight: .semibold)
        heading.setAccessibilityIdentifier("onboarding.prompt")
        let firstKeyNote = target.map { configuration.automaticEnabled && $0.shortcut.keyCode == DockMapping.keyCodes[0] ? " 首键位于数字 1 左侧。" : "" } ?? ""
        let note = SettingsUI.text(detail + firstKeyNote, size: 11, secondary: true)
        var controls: [NSView] = []
        if let target {
            let value = KeyLabels.text(target.shortcut)
            let key = SettingsUI.text(value, size: 23, weight: .semibold)
            let font = NSFont.monospacedSystemFont(ofSize: value.count > 14 ? 15 : (value.count > 7 ? 17 : 23), weight: .semibold)
            key.font = font; key.textColor = .controlAccentColor
            let width = min(220, max(88, (value as NSString).size(withAttributes: [.font: font]).width + 20))
            key.alignment = .center; key.widthAnchor.constraint(equalToConstant: width).isActive = true
            controls.append(key)
        }
        controls += [SettingsUI.vertical([heading, note], spacing: 4), SettingsUI.spacer()]
        if target != nil && !configuration.enabled {
            let enable = ActionButton("启用快捷键") { [weak self] in self?.toggleEnabled() }
            enable.setAccessibilityIdentifier("onboarding.enable"); controls.append(enable)
        }
        let dismiss = ActionButton("知道了") { [weak self] in self?.finishOnboarding() }
        dismiss.setAccessibilityIdentifier("onboarding.skip"); controls.append(dismiss)
        return SettingsUI.group([SettingsUI.horizontal(controls)])
    }

    private func automaticPane() -> NSView {
        func key(_ symbol: String, _ name: String, _ flag: UInt32, _ width: CGFloat) -> ModifierKeyButton {
            let button = ModifierKeyButton(symbol: symbol, name: name, selected: configuration.automaticModifiers & flag != 0, width: width) { [weak self] in
                guard let self else { return }; var next = self.configuration; next.automaticModifiers ^= flag; self.commit(next)
            }
            button.setAccessibilityIdentifier("modifier.\(name.lowercased())")
            button.isEnabled = configuration.automaticEnabled
            return button
        }
        let keyboard = SettingsUI.vertical([
            SettingsUI.horizontal([key("⇧", "Shift", Shortcut.shift, 168), QuietKeyView("Z", width: 76), QuietKeyView("X", width: 76)], spacing: 8),
            SettingsUI.horizontal([QuietKeyView("fn", width: 52), key("⌃", "Control", Shortcut.control, 84), key("⌥", "Option", Shortcut.option, 84), key("⌘", "Command", Shortcut.command, 92)], spacing: 8)
        ], spacing: 3)
        let names = [("Control", Shortcut.control), ("Option", Shortcut.option), ("Shift", Shortcut.shift), ("Command", Shortcut.command)].filter { configuration.automaticModifiers & $0.1 != 0 }.map { $0.0 }.joined(separator: " + ")
        let keyArea = SettingsUI.vertical([SettingsUI.text("选择要按住的键", size: 16, weight: .semibold), keyboard, SettingsUI.text("已选 \(names)，可组合使用", size: 11, secondary: true)], spacing: 10)
        keyArea.widthAnchor.constraint(equalToConstant: 336).isActive = true
        let samplePosition = apps.indices.prefix(DockMapping.keyCodes.count).first { !configuration.disabledPositions.contains($0) }
        let sampleCode = samplePosition.map { DockMapping.keyCodes[$0] } ?? DockMapping.keyCodes[0]
        let sampleApps = samplePosition.map { Array(apps[$0...].prefix(3)) } ?? Array(apps.prefix(3))
        let journey = DockJourneyView(shortcut: KeyLabels.text(Shortcut(keyCode: sampleCode, modifiers: configuration.automaticModifiers)), images: sampleApps.map { NSWorkspace.shared.icon(forFile: $0.path) })
        let firstKey = KeyLabels.text(Shortcut(keyCode: DockMapping.keyCodes[0], modifiers: configuration.automaticModifiers))
        let secondKey = KeyLabels.text(Shortcut(keyCode: DockMapping.keyCodes[1], modifiers: configuration.automaticModifiers))
        let rule = SettingsUI.text("\(firstKey) 打开 Dock 中第一个应用，\(secondKey) 打开第二个，依此类推。", size: 13)
        rule.setAccessibilityIdentifier("dock.mappingRule")
        let hero = SettingsUI.group([SettingsUI.horizontal([keyArea, SettingsUI.spacer(), journey], spacing: 12), rule])
        hero.alphaValue = configuration.automaticEnabled ? 1 : 0.55
        let toggle = ActionButton("启用 Dock 自动映射", checked: configuration.automaticEnabled) { [weak self] in
            guard let self else { return }; var next = self.configuration; next.automaticEnabled.toggle(); self.commit(next)
        }
        let refresh = ActionButton("") { [weak self] in self?.readDockAndReconcile(force: true) }
        refresh.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "刷新 Dock")
        refresh.isBordered = false; refresh.toolTip = "刷新 Dock"; refresh.setAccessibilityIdentifier("dock.refresh")
        var views: [NSView] = []
        if let notice = conflictNotice(automatic: true) { views.append(notice) }
        if let hint = quickStartHint() { views.append(hint) }
        let previewOnly = !configuration.enabled || runtimePauseReason != nil
        views += [hero, SettingsUI.horizontal([SettingsUI.text("Dock 应用与快捷键" + (previewOnly ? " · 预览" : ""), size: 14, weight: .semibold), SettingsUI.spacer(), toggle, refresh])]
        toggle.setAccessibilityIdentifier("dock.automaticEnabled")
        if !configuration.automaticEnabled {
            views.append(SettingsUI.text("自动映射已停用 · 下方为保存的键位预览，手动绑定仍可使用。重新启用后按当前 Dock 顺序恢复。", size: 12, secondary: true))
        }
        let visible = Array(apps.prefix(DockMapping.keyCodes.count))
        if visible.isEmpty { views.append(SettingsUI.group([SettingsUI.text("还没有读到 Dock 应用", size: 14, weight: .medium), SettingsUI.text("点击刷新，或在手动绑定中添加应用。", size: 12, secondary: true)])) }
        for start in stride(from: 0, to: visible.count, by: 6) {
            var tiles: [NSView] = []
            for position in start..<min(start + 6, visible.count) {
                let app = visible[position]
                let shortcut = Shortcut(keyCode: DockMapping.keyCodes[position], modifiers: configuration.automaticModifiers)
                let active = !configuration.disabledPositions.contains(position)
                var applicationIssue: String?
                do { _ = try AppResolver.resolve(app) } catch { applicationIssue = error.localizedDescription }
                let conflict = currentConflicts.contains { $0.automaticPositions.contains(position) }
                let mapped = configuration.automaticEnabled && active && applicationIssue == nil && !previewOnly
                let badge = SettingsUI.text(KeyLabels.text(shortcut), size: 12, weight: .semibold)
                badge.maximumNumberOfLines = 2
                badge.font = .monospacedSystemFont(ofSize: 12, weight: .semibold); badge.textColor = mapped ? .controlAccentColor : .secondaryLabelColor; badge.alignment = .center
                let image = NSImageView(image: NSWorkspace.shared.icon(forFile: app.path))
                image.widthAnchor.constraint(equalToConstant: 36).isActive = true; image.heightAnchor.constraint(equalToConstant: 36).isActive = true
                image.alphaValue = mapped ? 1 : (configuration.automaticEnabled && active && applicationIssue == nil ? 0.65 : 0.35)
                let name = NSTextField(labelWithString: app.name); name.font = .systemFont(ofSize: 11); name.alignment = .center
                name.lineBreakMode = .byTruncatingTail; name.widthAnchor.constraint(equalToConstant: 88).isActive = true
                let toggle = ActionButton("", checked: active) { [weak self] in
                    guard let self else { return }; var next = self.configuration
                    if active { next.disabledPositions.insert(position) } else { next.disabledPositions.remove(position) }
                    self.commit(next)
                }
                toggle.setAccessibilityLabel("启用 Dock 第\(position + 1)项：\(app.name)")
                toggle.setAccessibilityIdentifier("dock.position.\(position)")
                toggle.isEnabled = configuration.automaticEnabled
                let tile = NSStackView(views: [badge, image, name, toggle]); tile.orientation = .vertical; tile.alignment = .centerX; tile.spacing = 4
                badge.widthAnchor.constraint(equalTo: tile.widthAnchor).isActive = true
                tile.toolTip = app.name + " · " + KeyLabels.text(shortcut) + (applicationIssue.map { "\n" + $0 } ?? "")
                if applicationIssue != nil { badge.textColor = .systemOrange; name.stringValue = app.name + " · 不可用" }
                if conflict { badge.textColor = .systemOrange; name.textColor = .systemOrange; tile.toolTip = (tile.toolTip ?? "") + "\n快捷键冲突，请修改或停用其中一项。" }
                tiles.append(tile)
            }
            while tiles.count < 6 { tiles.append(NSView()) }
            let gridRow = SettingsUI.horizontal(tiles, spacing: 8); gridRow.distribution = .fillEqually; gridRow.alignment = .top
            views.append(gridRow)
        }
        var hint = "首键位于数字 1 左侧，其后依次为 1～0。取消勾选可停用对应快捷键。"
        if apps.count > DockMapping.keyCodes.count {
            hint += "\n自动映射支持前 11 个 Dock 应用。" + apps.dropFirst(DockMapping.keyCodes.count).map(\.name).joined(separator: "、") + "可在“手动绑定”中设置快捷键。"
        }
        views.append(SettingsUI.text(hint, size: 11, secondary: true))
        return pane(views)
    }

    private func manualPane() -> NSView {
        let ids = Set(currentConflicts.flatMap(\.manualIDs))
        let list = ManualBindingsList(entries: configuration.manual, selectedID: selectedManualID, conflictingIDs: ids, onSelect: { [weak self] in self?.selectedManualID = $0 },
            onAdd: { [weak self] in self?.chooseApplication(editing: nil) },
            onEdit: { [weak self] entry in self?.record(entry.application, editing: entry.id, initial: entry.shortcut) },
            onToggle: { [weak self] entry in
                guard let self else { return }; var next = self.configuration
                if let index = next.manual.firstIndex(where: { $0.id == entry.id }) { next.manual[index].enabled.toggle() }
                self.commit(next)
            },
            onReplace: { [weak self] entry in self?.chooseApplication(editing: entry.id) },
            onRemove: { [weak self] entry in
                guard let self else { return }; var next = self.configuration
                next.manual.removeAll { $0.id == entry.id }; self.commit(next)
            })
        list.heightAnchor.constraint(greaterThanOrEqualToConstant: 420).isActive = true
        list.setAccessibilityIdentifier("manual.list")
        var views: [NSView] = []
        if let notice = conflictNotice(automatic: false) { views.append(notice) }
        if !configuration.automaticEnabled, let hint = quickStartHint() { views.append(hint) }
        views += [SettingsUI.text("你的应用，你的快捷键", size: 16, weight: .semibold), list]
        if !configuration.manual.isEmpty { views.append(SettingsUI.text("点击右侧快捷键直接修改。应用不必固定在 Dock 中。", size: 12, secondary: true)) }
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
        let loginState: String
        switch service.status {
        case .enabled: loginState = "已开启，下次登录时自动运行。"
        case .requiresApproval: loginState = "等待批准，请在系统登录项中允许 DockKeys。"
        case .notRegistered: loginState = "已关闭，登录时不会自动运行。"
        case .notFound: loginState = "系统暂未找到此登录项，可开启后检查系统设置。"
        @unknown default: loginState = "请到系统登录项查看当前状态。"
        }
        let guide = ActionButton("再次查看使用引导…") { [weak self] in self?.showOnboarding() }
        guide.setAccessibilityIdentifier("onboarding.reopen")
        var views: [NSView] = [SettingsUI.horizontal([SettingsUI.heading("通用", detail: "启动、菜单栏与本地配置。"), SettingsUI.spacer(), guide]),
            SettingsUI.text("启动与显示", size: 12, weight: .semibold, secondary: true),
            SettingsUI.group([login, SettingsUI.text(loginState, size: 12, secondary: true), SettingsUI.horizontal([ActionButton("打开系统登录项…") { SMAppService.openSystemSettingsLoginItems() }, SettingsUI.spacer()]), SettingsUI.separator(), icon,
                SettingsUI.text("隐藏菜单栏图标后，重新打开 DockKeys 即可返回设置。关闭窗口会继续在后台运行。", size: 12, secondary: true)]),
            SettingsUI.text("数据与隐私", size: 12, weight: .semibold, secondary: true),
            SettingsUI.group([SettingsUI.text("设置只保存在这台 Mac 上", weight: .medium), SettingsUI.text("无需账户，无云同步，不记录输入或应用使用历史。", size: 12, secondary: true), SettingsUI.separator(), SettingsUI.horizontal([ActionButton("备份配置并恢复默认…") { [weak self] in self?.resetConfiguration() }, SettingsUI.spacer()])]),
            SettingsUI.text("DockKeys 0.1.0 · 首版完全免费\nApple Silicon · macOS 15.2 起开发，目前已验证 macOS 27.2", size: 11, secondary: true)]
        if let loadError { views.append(SettingsUI.text("配置读取错误：\(loadError)", size: 12)) }
        return pane(views)
    }

    private func chooseApplication(editing id: UUID?) {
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
