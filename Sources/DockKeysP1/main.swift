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
    private var dockError: DockReadFailure?
    private var lastSuccessfulSync: Date?
    private var loadError: Error?
    private var runtimeFailure: Error?
    private var runtimePauseReason: RuntimePauseReason?
    private var serviceError: Error?
    private var selectedManualID: UUID?
    private var rejectedConfiguration: Configuration?
    private var renderedLanguage = L10n.language
    private var hasEnabledBefore = UserDefaults.standard.bool(forKey: "shortcuts.hasBeenEnabled") || UserDefaults.standard.bool(forKey: "shortcuts.takeoverAcknowledged")
    private var issues: [Shortcut: String] = [:]
    private var center: HotKeyCenter?
    private let switcher = AppSwitcher()
    private let switchFeedback = AppSwitchFeedback()
    private var switchRequest = UUID()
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
    private var message = L10n.tr("Review the mappings, then enable shortcuts.")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        store = ConfigurationStore(url: support.appendingPathComponent("DockKeys/configuration.json"))
        do { configuration = try store.load(); if configuration.enabled { message = L10n.tr("Your saved shortcut settings have been restored.") } }
        catch { loadError = error; message = L10n.tr("Settings could not be loaded. The original file was kept. Back up and reset it in General settings.") }
        if configuration.enabled { hasEnabledBefore = true; UserDefaults.standard.set(true, forKey: "shortcuts.hasBeenEnabled") }
        else if hasEnabledBefore && loadError == nil { message = L10n.tr("Shortcuts are paused. Turn on the switch at the top right to resume.") }
        do { center = try HotKeyCenter() }
        catch { serviceError = error; message = error.localizedDescription }
        switcher.onResult = { [weak self] in self?.message = $0; self?.refreshStatus() }
        center?.onPress = { [weak self] binding in
            guard let self else { return }
            let request = UUID(); self.switchRequest = request
            self.switchFeedback.dismiss()
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            let attempt = self.onboardingVisible ? self.quickStart.attempt(for: binding) : nil
            self.switcher.toggle(binding.application) { [weak self] outcome in
                guard let self else { return }
                if self.switchRequest == request, outcome == .shown,
                   let running = NSWorkspace.shared.frontmostApplication,
                   running.bundleIdentifier == binding.application.bundleID,
                   let url = running.bundleURL, let screen {
                    self.switchFeedback.show(name: running.localizedName ?? binding.application.name,
                                             icon: NSWorkspace.shared.icon(forFile: url.path), on: screen)
                }
                guard self.onboardingVisible, let attempt else { return }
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
        if window == nil {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 790), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
            window.title = "DockKeys"; window.minSize = NSSize(width: 740, height: 700); window.center()
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("DockKeysSettingsVisual")
        } else {
            // Keep the window's visibility, minimized state and position when changing languages.
            window.contentView = NSView(frame: window.contentView?.bounds ?? .zero)
        }
        window.backgroundColor = .windowBackgroundColor
        tabs.delegate = self; tabs.tabViewType = .noTabsNoBorder
        tabs.setContentHuggingPriority(.init(1), for: .vertical)
        navigation = SettingsNavigationControl(labels: [L10n.tr("Automatic"), L10n.tr("Manual")], trackingMode: .selectOne, target: self, action: #selector(changePage))
        navigation.segmentStyle = .rounded
        navigation.focusRingType = .none
        navigation.setContentHuggingPriority(.required, for: .horizontal)
        navigation.setContentCompressionResistancePriority(.required, for: .horizontal)
        navigation.setAccessibilityIdentifier("settings.navigation")
        let logo = NSImageView(image: DockKeysBrand.image(size: 64))
        logo.widthAnchor.constraint(equalToConstant: 54).isActive = true; logo.heightAnchor.constraint(equalToConstant: 54).isActive = true
        logo.setAccessibilityLabel(L10n.tr("DockKeys logo"))
        let brand = SettingsUI.horizontal([logo, SettingsUI.vertical([SettingsUI.text("DockKeys", size: 24, weight: .bold), SettingsUI.text(L10n.tr("Open or hide apps with a shortcut"), size: 11, secondary: true)], spacing: 4)], spacing: 12)
        status.font = .systemFont(ofSize: 11, weight: .medium)
        status.setAccessibilityIdentifier("runtime.status")
        enabled = NSSwitch(); enabled.target = self; enabled.action = #selector(toggleEnabled)
        enabled.setAccessibilityIdentifier("runtime.toggle"); enabled.setAccessibilityLabel(L10n.tr("Enable global shortcuts"))
        let running = SettingsUI.vertical([SettingsUI.horizontal([SettingsUI.spacer(), SettingsUI.text(L10n.tr("Shortcuts"), size: 12), enabled]), status], spacing: 5)
        running.widthAnchor.constraint(equalToConstant: 168).isActive = true
        generalButton = ActionButton("") { [weak self] in self?.showGeneralSettings() }
        generalButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: L10n.tr("General settings"))
        generalButton.isBordered = false; generalButton.toolTip = L10n.tr("General settings"); generalButton.setAccessibilityIdentifier("settings.general")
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
        recovery = ActionButton(L10n.tr("View Conflicts")) { [weak self] in self?.showConflictBindings() }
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
        menu.addItem(withTitle: L10n.tr("Settings…"), action: #selector(showGeneralSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: L10n.tr("Quick Start…"), action: #selector(showOnboarding), keyEquivalent: "").target = self
        let toggle = menu.addItem(withTitle: L10n.tr("Enable Shortcuts"), action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self; toggleMenuItem = toggle
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.tr("Quit DockKeys"), action: #selector(quit), keyEquivalent: "q").target = self
        item.submenu = menu; main.addItem(item)
        let edit = NSMenuItem(); let editMenu = NSMenu(title: L10n.tr("Edit"))
        for (title, action, key) in [(L10n.tr("Undo"), "undo:", "z"),(L10n.tr("Cut"), "cut:", "x"),(L10n.tr("Copy"), "copy:", "c"),(L10n.tr("Paste"), "paste:", "v"),(L10n.tr("Select All"), "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        edit.submenu = editMenu; main.addItem(edit)
        let windowItem = NSMenuItem(); let windowMenu = NSMenu(title: L10n.tr("Window"))
        windowMenu.addItem(withTitle: L10n.tr("Close Settings Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: L10n.tr("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: L10n.tr("Bring All to Front"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu; main.addItem(windowItem)
        NSApp.mainMenu = main; NSApp.windowsMenu = windowMenu
    }

    @objc private func showGeneralSettings() {
        tabs.selectTabViewItem(withIdentifier: "general"); showSettings(); updateNavigation()
    }
    @objc func showSettings() { readDockAndReconcile(force: true); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    @objc func quit() { center?.clear(); NSApp.terminate(nil) }
    @objc private func changeLanguage(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String,
              let preference = InterfaceLanguage(rawValue: raw) else { return }
        L10n.setPreference(preference)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.renderedLanguage != L10n.language { self.rebuildLocalizedUI() }
            else { self.render() }
        }
    }

    private func rebuildLocalizedUI() {
        renderedLanguage = L10n.language
        // Refresh localized error details without adopting an externally changed profile.
        if loadError != nil {
            do { _ = try store.load() } catch { loadError = error }
        }
        let focusID = (window.firstResponder as? NSView)?.accessibilityIdentifier()
        makeWindow()
        makeMainMenu()
        message = L10n.tr("Language updated.")
        readDockAndReconcile(force: true)
        if let focusID, let view = SettingsUI.findView(withIdentifier: focusID, in: window.contentView!) { window.makeFirstResponder(view) }
        else if let picker = SettingsUI.findView(withIdentifier: "settings.language", in: window.contentView!) { window.makeFirstResponder(picker) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showSettings(); return true }
    func applicationWillTerminate(_ notification: Notification) { center?.clear(); timer?.invalidate() }

    private func usablePlan(_ candidate: Configuration, previous: Configuration? = nil) throws -> ([PlannedBinding], [Shortcut: String]) {
        if candidate.enabled && candidate.automaticEnabled, let dockError { throw dockError }
        let plan = try previous.map { try BindingPlanner.planTransition(from: $0, to: candidate, automaticApps: apps) } ?? BindingPlanner.plan(candidate, automaticApps: apps)
        var failures: [Shortcut: String] = [:]
        let usable = plan.filter { item in
            do { _ = try AppResolver.resolve(item.application); return true }
            catch { failures[item.shortcut] = error.localizedDescription; return false }
        }
        return (usable, failures)
    }

    private func commit(_ candidate: Configuration) {
        rejectedConfiguration = nil
        do {
            guard loadError == nil else { throw AppFailure(key: "The original settings could not be read. Back up and reset them before making changes.") }
            guard let center else { throw AppFailure(key: "The shortcut service is unavailable. Restart DockKeys.") }
            let (plan, failures) = try usablePlan(candidate, previous: configuration)
            try center.replace(candidate.enabled && !recording ? plan : [], persist: { try self.store.save(candidate) })
            configuration = candidate; issues = failures; runtimeFailure = nil; runtimePauseReason = nil
            if candidate.enabled { hasEnabledBefore = true; UserDefaults.standard.set(true, forKey: "shortcuts.hasBeenEnabled") }
            message = candidate.enabled ? L10n.tr("Settings saved.") : (hasEnabledBefore ? L10n.tr("Shortcuts paused. Your settings were kept.") : L10n.tr("Settings saved. Enable shortcuts to start using them."))
        } catch {
            message = error.localizedDescription
            if let error = error as? ConfigurationError, case .conflict = error {
                rejectedConfiguration = candidate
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
            if wasSuspended { message = L10n.tr("Shortcuts have resumed with the current mappings.") }
        } catch {
            // An external Dock change must not keep the stale positional bindings alive.
            center?.clear(); runtimeFailure = error
            if let error = error as? ConfigurationError, case .conflict = error { runtimePauseReason = .conflict }
            else if configuration.automaticEnabled && dockError != nil { runtimePauseReason = .dockUnavailable }
            else { runtimePauseReason = .shortcutsUnavailable }
        }
    }

    private func readDockAndReconcile(force: Bool = false) {
        if !recording && NSApp.modalWindow == nil {
            L10n.refreshSystemLanguage()
            if renderedLanguage != L10n.language { rebuildLocalizedUI(); return }
        }
        pollCount += 1
        let result = readFixedDock()
        if result.error == nil { lastSuccessfulSync = Date() }
        let last = lastSuccessfulSync.map { $0.formatted(date: .omitted, time: .standard) } ?? L10n.tr("Not yet synced")
        sync.stringValue = result.error.map { L10n.tr("Dock sync failed: %@ · Last synced: %@", $0.localizedDescription, last) } ?? L10n.tr("Dock synced · %@ · Pinned apps only", last)
        if force || result.apps != apps || result.error != dockError {
            if result.apps != apps || result.error != dockError {
                if rejectedConfiguration != nil { message = L10n.tr("The Dock has changed. Your last edit was not saved.") }
                rejectedConfiguration = nil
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
            let alert = NSAlert(); alert.messageText = L10n.tr("Enable DockKeys shortcuts?")
            alert.informativeText = L10n.tr("DockKeys will handle the configured shortcuts. This may replace actions such as switching browser tabs. You can change the modifier keys or pause shortcuts using the switch or menu bar.")
            alert.addButton(withTitle: L10n.tr("Enable Shortcuts")); alert.addButton(withTitle: L10n.tr("Not Now"))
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
            status.stringValue = L10n.tr("● Settings Need Repair"); status.textColor = .systemOrange
            feedback.stringValue = L10n.tr("Could not load settings: %@ Back up and reset them in General settings.", loadError?.localizedDescription ?? "")
        case .serviceUnavailable:
            status.stringValue = L10n.tr("● Service Unavailable"); status.textColor = .systemOrange
            feedback.stringValue = L10n.tr("%@ Quit and reopen DockKeys.", serviceError?.localizedDescription ?? L10n.tr("The shortcut service could not be initialized."))
        case .recording:
            status.stringValue = L10n.tr("● Recording Shortcut")
            feedback.stringValue = L10n.tr("Global shortcuts are temporarily released. Finish or cancel to restore them.")
        case .notEnabled:
            status.stringValue = L10n.tr("● Not Enabled"); feedback.stringValue = message
        case .paused:
            status.stringValue = L10n.tr("● Paused"); feedback.stringValue = message
        case .suspended(let reason):
            switch reason {
            case .conflict: status.stringValue = L10n.tr("● Conflict · Paused")
            case .dockUnavailable: status.stringValue = L10n.tr("● Dock Sync Failed · Paused")
            case .shortcutsUnavailable: status.stringValue = L10n.tr("● Shortcut Error · Paused")
            }
            status.textColor = .systemOrange; feedback.textColor = .systemOrange
            feedback.stringValue = runtimeFailure?.localizedDescription ?? ""
        case .running(let count):
            status.stringValue = L10n.tr("● Running · %ld active", count); status.textColor = .systemGreen
            feedback.stringValue = message
        case .partiallyAvailable(let active, let unavailable):
            status.stringValue = L10n.tr("● Unavailable apps: %ld", unavailable); status.textColor = .systemOrange
            feedback.stringValue = L10n.tr("Working shortcuts: %ld. Check the marked apps or replace their targets in Manual. %@", active, message)
        case .applicationsUnavailable(let count):
            status.stringValue = L10n.tr("● Unavailable apps: %ld", count); status.textColor = .systemOrange
            feedback.stringValue = L10n.tr("No shortcuts are available. Check the marked apps or replace their targets in Manual.")
        case .noBindings:
            status.stringValue = L10n.tr("● No Enabled Bindings")
            feedback.stringValue = L10n.tr("Turn on automatic Dock mapping, or add and enable an app in Manual.")
        }
        recovery.isHidden = true
        if !currentConflicts.isEmpty {
            recovery.title = L10n.tr("View Conflicts"); recovery.isHidden = false
            recovery.perform = { [weak self] in self?.showConflictBindings() }
        } else if loadError != nil {
            recovery.title = L10n.tr("Repair Settings"); recovery.isHidden = false
            recovery.perform = { [weak self] in self?.showGeneralSettings() }
        } else if runtimePauseReason != nil {
            recovery.title = L10n.tr("Retry"); recovery.isHidden = false
            recovery.perform = { [weak self] in self?.readDockAndReconcile(force: true) }
        }
        updateMenuBar()
    }

    private var currentConflicts: [BindingConflict] {
        let actual = BindingConflictLocator.conflicts(in: configuration, automaticApps: apps)
        return actual.isEmpty ? rejectedConfiguration.map { BindingConflictLocator.conflicts(in: $0, automaticApps: apps) } ?? [] : actual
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
        let prefix = actual.isEmpty ? L10n.tr("Changes were not saved. Your previous settings were kept.\n") : L10n.tr("These bindings share a shortcut. Change one or disable it.\n")
        let text = SettingsUI.text(prefix + conflicts.map { KeyLabels.text($0.shortcut) + L10n.tr("owner.separator") + $0.owners.joined(separator: L10n.tr("list.separator")) }.joined(separator: "\n"), size: 12)
        text.textColor = .systemOrange; text.setAccessibilityIdentifier("conflict.details")
        var views: [NSView] = [text]
        if automatic && conflicts.contains(where: { !$0.manualIDs.isEmpty }) {
            views.append(SettingsUI.horizontal([ActionButton(L10n.tr("View Manual Bindings")) { [weak self] in self?.showConflictBindings() }, SettingsUI.spacer()]))
        } else if !automatic && conflicts.contains(where: { !$0.automaticPositions.isEmpty }) {
            views.append(SettingsUI.horizontal([ActionButton(L10n.tr("View Dock Position")) { [weak self] in self?.showConflictBindings(preferAutomatic: true) }, SettingsUI.spacer()]))
        }
        return SettingsUI.group(views)
    }

    private func updateMenuBar() {
        let toggleTitle = configuration.enabled ? L10n.tr("Pause Shortcuts") : (hasEnabledBefore ? L10n.tr("Resume Shortcuts") : L10n.tr("Enable Shortcuts"))
        toggleMenuItem?.title = toggleTitle
        if !configuration.showMenuBarIcon {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem); self.statusItem = nil }
            return
        }
        if statusItem == nil { statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); statusItem?.button?.title = "DK" }
        let menu = NSMenu()
        menu.addItem(withTitle: L10n.tr("Settings…"), action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: L10n.tr("Quick Start…"), action: #selector(showOnboarding), keyEquivalent: "").target = self
        menu.addItem(withTitle: toggleTitle, action: #selector(toggleEnabled), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.tr("Quit DockKeys"), action: #selector(quit), keyEquivalent: "q").target = self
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
        addTab("automatic", L10n.tr("Dock Order"), automaticPane())
        addTab("manual", L10n.tr("Custom Bindings"), manualPane())
        addTab("general", L10n.tr("General"), generalPane())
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
            title = live ? (quickStart.stage == .hide ? L10n.tr("Press again to hide %@", target.application.name) : L10n.tr("Press the shortcut to open %@", target.application.name)) : (configuration.enabled ? L10n.tr("Resume shortcuts to open apps") : L10n.tr("Enable shortcuts to open apps"))
            detail = live || !configuration.enabled ? (quickStart.stage == .hide ? L10n.tr("Use the same shortcut to hide the foreground app.") : L10n.tr("Press it again to hide the app.")) : L10n.tr("Resolve the issue shown below, then refresh the mappings.")
        } else {
            title = L10n.tr("Set up an available shortcut first")
            detail = L10n.tr("Turn on automatic mapping or add a manual binding. See the message below for details.")
        }
        let heading = SettingsUI.text(title, size: 14, weight: .semibold)
        heading.setAccessibilityIdentifier("onboarding.prompt")
        let firstKeyNote = target.map { configuration.automaticEnabled && $0.shortcut.keyCode == DockMapping.keyCodes[0] ? L10n.tr(" The first key is left of 1.") : "" } ?? ""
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
            let enable = ActionButton(L10n.tr("Enable Shortcuts")) { [weak self] in self?.toggleEnabled() }
            enable.setAccessibilityIdentifier("onboarding.enable"); controls.append(enable)
        }
        let dismiss = ActionButton(L10n.tr("Got It")) { [weak self] in self?.finishOnboarding() }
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
        let keyArea = SettingsUI.vertical([SettingsUI.text(L10n.tr("Choose which keys to hold"), size: 16, weight: .semibold), keyboard, SettingsUI.text(L10n.tr("Selected: %@", names), size: 11, secondary: true)], spacing: 10)
        keyArea.widthAnchor.constraint(equalToConstant: 336).isActive = true
        let samplePosition = apps.indices.prefix(DockMapping.keyCodes.count).first { !configuration.disabledPositions.contains($0) }
        let sampleCode = samplePosition.map { DockMapping.keyCodes[$0] } ?? DockMapping.keyCodes[0]
        let sampleApps = samplePosition.map { Array(apps[$0...].prefix(3)) } ?? Array(apps.prefix(3))
        let journey = DockJourneyView(shortcut: KeyLabels.text(Shortcut(keyCode: sampleCode, modifiers: configuration.automaticModifiers)), images: sampleApps.map { NSWorkspace.shared.icon(forFile: $0.path) })
        let firstKey = KeyLabels.text(Shortcut(keyCode: DockMapping.keyCodes[0], modifiers: configuration.automaticModifiers))
        let secondKey = KeyLabels.text(Shortcut(keyCode: DockMapping.keyCodes[1], modifiers: configuration.automaticModifiers))
        let rule = SettingsUI.text(L10n.tr("%@ opens the first Dock app, %@ the second, and so on.", firstKey, secondKey), size: 13)
        rule.setAccessibilityIdentifier("dock.mappingRule")
        let hero = SettingsUI.group([SettingsUI.horizontal([keyArea, SettingsUI.spacer(), journey], spacing: 12), rule])
        hero.alphaValue = configuration.automaticEnabled ? 1 : 0.55
        let toggle = ActionButton(L10n.tr("Automatic Dock Mapping"), checked: configuration.automaticEnabled) { [weak self] in
            guard let self else { return }; var next = self.configuration; next.automaticEnabled.toggle(); self.commit(next)
        }
        let refresh = ActionButton("") { [weak self] in self?.readDockAndReconcile(force: true) }
        refresh.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: L10n.tr("Refresh Dock"))
        refresh.isBordered = false; refresh.toolTip = L10n.tr("Refresh Dock"); refresh.setAccessibilityIdentifier("dock.refresh")
        var views: [NSView] = []
        if let notice = conflictNotice(automatic: true) { views.append(notice) }
        if let hint = quickStartHint() { views.append(hint) }
        let previewOnly = !configuration.enabled || runtimePauseReason != nil
        views += [hero, SettingsUI.horizontal([SettingsUI.text(L10n.tr("Dock Apps and Shortcuts") + (previewOnly ? L10n.tr(" · Preview") : ""), size: 14, weight: .semibold), SettingsUI.spacer(), toggle, refresh])]
        toggle.setAccessibilityIdentifier("dock.automaticEnabled")
        if !configuration.automaticEnabled {
            views.append(SettingsUI.text(L10n.tr("Automatic mapping is off. These are saved mappings; manual bindings still work. Turn it on to use the current Dock order."), size: 12, secondary: true))
        }
        let visible = Array(apps.prefix(DockMapping.keyCodes.count))
        if visible.isEmpty { views.append(SettingsUI.group([SettingsUI.text(L10n.tr("No Dock apps found yet"), size: 14, weight: .medium), SettingsUI.text(L10n.tr("Refresh the Dock, or add an app in Manual."), size: 12, secondary: true)])) }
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
                toggle.setAccessibilityLabel(L10n.tr("Enable Dock position %ld: %@", position + 1, app.name))
                toggle.setAccessibilityIdentifier("dock.position.\(position)")
                toggle.isEnabled = configuration.automaticEnabled
                let tile = NSStackView(views: [badge, image, name, toggle]); tile.orientation = .vertical; tile.alignment = .centerX; tile.spacing = 4
                badge.widthAnchor.constraint(equalTo: tile.widthAnchor).isActive = true
                tile.toolTip = app.name + " · " + KeyLabels.text(shortcut) + (applicationIssue.map { "\n" + $0 } ?? "")
                if applicationIssue != nil { badge.textColor = .systemOrange; name.stringValue = app.name + L10n.tr(" · Unavailable") }
                if conflict { badge.textColor = .systemOrange; name.textColor = .systemOrange; tile.toolTip = (tile.toolTip ?? "") + L10n.tr("\nShortcut conflict. Change or disable one binding.") }
                tiles.append(tile)
            }
            while tiles.count < 6 { tiles.append(NSView()) }
            let gridRow = SettingsUI.horizontal(tiles, spacing: 8); gridRow.distribution = .fillEqually; gridRow.alignment = .top
            views.append(gridRow)
        }
        var hint = L10n.tr("Start with the key left of 1, followed by 1–0. Uncheck an app to disable its shortcut.")
        if apps.count > DockMapping.keyCodes.count {
            hint += L10n.tr("\nAutomatic mapping covers the first 11 Dock apps. ") + apps.dropFirst(DockMapping.keyCodes.count).map(\.name).joined(separator: L10n.tr("list.separator")) + L10n.tr(" can be assigned shortcuts in Manual.")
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
        views += [SettingsUI.text(L10n.tr("Your Apps, Your Shortcuts"), size: 16, weight: .semibold), list]
        if !configuration.manual.isEmpty { views.append(SettingsUI.text(L10n.tr("Click a shortcut to edit it. Apps do not need to be pinned to the Dock."), size: 12, secondary: true)) }
        return pane(views)
    }

    private func generalPane() -> NSView {
        let language = NSPopUpButton(frame: .zero, pullsDown: false)
        let choices: [(InterfaceLanguage, String)] = [(.system, L10n.tr("Follow System")), (.simplifiedChinese, "简体中文"), (.english, "English")]
        for (preference, title) in choices { language.addItem(withTitle: title); language.lastItem?.representedObject = preference.rawValue }
        language.selectItem(at: choices.firstIndex { $0.0 == L10n.preference } ?? 0)
        language.target = self; language.action = #selector(changeLanguage(_:))
        language.setAccessibilityIdentifier("settings.language"); language.setAccessibilityLabel(L10n.tr("Interface language"))
        language.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let languageGroup = SettingsUI.group([
            SettingsUI.horizontal([SettingsUI.text(L10n.tr("Language"), weight: .medium), SettingsUI.spacer(), language]),
            SettingsUI.text(L10n.tr("The interface updates immediately. System dialogs use the selected language after reopening DockKeys."), size: 12, secondary: true)
        ])
        let service = SMAppService.mainApp
        let login = ActionButton(L10n.tr("Launch at Login"), checked: service.status == .enabled || service.status == .requiresApproval) { [weak self] in
            guard let self else { return }
            do {
                if service.status == .enabled || service.status == .requiresApproval { try service.unregister() } else { try service.register() }
                self.message = service.status == .requiresApproval ? L10n.tr("Allow DockKeys in Login Items in System Settings.") : L10n.tr("Login launch settings updated.")
            } catch { self.message = L10n.tr("Could not update login launch: %@", error.localizedDescription) }
            self.render()
        }
        let icon = ActionButton(L10n.tr("Show Menu Bar Icon"), checked: configuration.showMenuBarIcon) { [weak self] in
            guard let self else { return }; var next = self.configuration; next.showMenuBarIcon.toggle(); self.commit(next)
        }
        let loginState: String
        switch service.status {
        case .enabled: loginState = L10n.tr("Enabled. DockKeys will launch when you log in.")
        case .requiresApproval: loginState = L10n.tr("Approval needed. Allow DockKeys in Login Items.")
        case .notRegistered: loginState = L10n.tr("Disabled. DockKeys will not launch when you log in.")
        case .notFound: loginState = L10n.tr("The login item was not found. Enable it and check System Settings.")
        @unknown default: loginState = L10n.tr("Check Login Items in System Settings for the current status.")
        }
        let guide = ActionButton(L10n.tr("Show Quick Start…")) { [weak self] in self?.showOnboarding() }
        guide.setAccessibilityIdentifier("onboarding.reopen")
        var views: [NSView] = [SettingsUI.horizontal([SettingsUI.heading(L10n.tr("General"), detail: L10n.tr("Startup, menu bar, and local settings.")), SettingsUI.spacer(), guide]),
            languageGroup,
            SettingsUI.text(L10n.tr("Startup and Display"), size: 12, weight: .semibold, secondary: true),
            SettingsUI.group([login, SettingsUI.text(loginState, size: 12, secondary: true), SettingsUI.horizontal([ActionButton(L10n.tr("Open Login Items…")) { SMAppService.openSystemSettingsLoginItems() }, SettingsUI.spacer()]), SettingsUI.separator(), icon,
                SettingsUI.text(L10n.tr("If the menu bar icon is hidden, reopen DockKeys to return here. Closing this window keeps shortcuts running."), size: 12, secondary: true)]),
            SettingsUI.text(L10n.tr("Data and Privacy"), size: 12, weight: .semibold, secondary: true),
            SettingsUI.group([SettingsUI.text(L10n.tr("Settings stay on this Mac"), weight: .medium), SettingsUI.text(L10n.tr("No account or cloud sync. Keystrokes and app usage history are not recorded."), size: 12, secondary: true), SettingsUI.separator(), SettingsUI.horizontal([ActionButton(L10n.tr("Back Up and Reset Settings…")) { [weak self] in self?.resetConfiguration() }, SettingsUI.spacer()])]),
            SettingsUI.text(L10n.tr("DockKeys %@ (%@) · Internal Beta · Free\nApple Silicon · macOS 15.2+, verified on macOS 27.2", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development", Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"), size: 11, secondary: true)]
        if let loadError { views.append(SettingsUI.text(L10n.tr("Settings error: %@", loadError.localizedDescription), size: 12)) }
        return pane(views)
    }

    private func chooseApplication(editing id: UUID?) {
        recording = true; center?.clear(); refreshStatus()
        defer { recording = false; readDockAndReconcile(force: true) }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.applicationBundle]; panel.allowsMultipleSelection = false
        panel.title = L10n.tr("Choose an application")
        panel.prompt = L10n.tr("Choose")
        panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let bundleID = ApplicationIdentity.bundleIdentifier(at: url) else { message = L10n.tr("Choose a Mac app with a valid bundle identity."); refreshStatus(); return }
        do {
            let bookmark = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil)
            let app = ApplicationReference(bundleID: bundleID, path: url.path, name: url.deletingPathExtension().lastPathComponent, bookmark: bookmark)
            if let id, let entry = configuration.manual.first(where: { $0.id == id }) {
                var next = configuration
                if let index = next.manual.firstIndex(where: { $0.id == id }) { next.manual[index].application = app }
                commit(next)
                _ = entry
            } else { record(app, editing: nil, initial: nil) }
        } catch { message = L10n.tr("Could not save access to the app: %@", error.localizedDescription); refreshStatus() }
    }

    private func record(_ app: ApplicationReference, editing id: UUID?, initial: Shortcut?) {
        recording = true; center?.clear(); refreshStatus()
        let alert = NSAlert(); alert.messageText = L10n.tr("Set a shortcut for %@", app.name)
        alert.informativeText = L10n.tr("Press a combination using Command, Option, Control, or Shift. Global shortcuts are released while recording. Press Esc to cancel.")
        alert.addButton(withTitle: L10n.tr("Save")); alert.addButton(withTitle: L10n.tr("Cancel")); alert.buttons[1].keyEquivalent = "\u{1b}"
        let field = NSTextField(labelWithString: initial.map(KeyLabels.text) ?? L10n.tr("Waiting for keys…")); field.font = .monospacedSystemFont(ofSize: 24, weight: .medium)
        field.frame = NSRect(x: 0, y: 0, width: 400, height: 45); alert.accessoryView = field
        var captured = initial
        alert.buttons[0].isEnabled = captured != nil
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard NSApp.keyWindow === alert.window else { return event }
            let modifiers = KeyLabels.modifiers(event.modifierFlags)
            if event.keyCode == 53 || (modifiers == 0 && [36,48,76].contains(event.keyCode)) { return event }
            let key = Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers)
            guard key.isValid, !key.isReservedByDockKeys else {
                field.stringValue = L10n.tr("Choose a different shortcut"); captured = nil; alert.buttons[0].isEnabled = false; return nil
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
        let alert = NSAlert(); alert.messageText = L10n.tr("Back up and reset settings?")
        alert.informativeText = L10n.tr("Your settings file will be kept as a backup. Shortcuts will pause and manual bindings will be removed. Login launch settings will stay unchanged.")
        alert.addButton(withTitle: L10n.tr("Back Up and Reset")); alert.addButton(withTitle: L10n.tr("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do { try store.backupAndReset(); configuration = Configuration(); loadError = nil; message = L10n.tr("Settings backed up and reset."); reconcile(); render() }
        catch { message = error.localizedDescription; refreshStatus() }
    }
}

let application = NSApplication.shared
let delegate = DockKeysApplication()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
