import AppKit
import DockKeysCore

/// A preview of the actual usable plan; viewing this page never registers a shortcut.
final class OnboardingView: NSView {
    init(bindings: [PlannedBinding], automatic: Bool, enabled: Bool, running: Bool, notice: String?, canEnable: Bool,
         onEnable: @escaping () -> Void, onSkip: @escaping () -> Void) {
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
        let title = SettingsUI.text("按一下，打开常用应用", size: 27, weight: .bold)
        let subtitle = SettingsUI.text("不用寻找图标。按下快捷键，让应用来到眼前。", size: 13, secondary: true)
        var views: [NSView] = [SettingsUI.vertical([title, subtitle], spacing: 8)]

        if !bindings.isEmpty {
            let cards = bindings.prefix(3).map { binding -> NSView in
                let key = SettingsUI.text(KeyLabels.text(binding.shortcut), size: 21, weight: .medium)
                key.font = .monospacedSystemFont(ofSize: 21, weight: .medium)
                key.textColor = .controlAccentColor; key.alignment = .center
                let keySurface = SettingsUI.group([key])
                let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: binding.application.path))
                icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
                icon.heightAnchor.constraint(equalToConstant: 48).isActive = true
                let arrow = SettingsUI.text("↓", size: 19, secondary: true); arrow.alignment = .center
                let name = SettingsUI.text(binding.application.name, size: 13, weight: .medium)
                name.alignment = .center; name.maximumNumberOfLines = 2
                let card = NSStackView(views: [keySurface, arrow, icon, name])
                card.orientation = .vertical; card.alignment = .centerX; card.spacing = 9
                keySurface.widthAnchor.constraint(equalTo: card.widthAnchor).isActive = true
                name.widthAnchor.constraint(equalTo: card.widthAnchor).isActive = true
                card.setAccessibilityLabel("\(KeyLabels.text(binding.shortcut)) 打开 \(binding.application.name)")
                return card
            }
            let row = SettingsUI.horizontal(cards, spacing: 24); row.distribution = .fillEqually; row.alignment = .top
            views.append(row)
            let count = bindings.count > 3 ? "展示前 3 个，共 \(bindings.count) 个快捷键。" : "共 \(bindings.count) 个快捷键。"
            views.append(SettingsUI.text("当前快捷键预览 · " + count + (automatic ? "自动映射跟随 Dock 顺序更新。" : "应用不必固定在 Dock 中。"), size: 11, secondary: true))
        }

        if automatic {
            let hint = PhysicalKeyHintView()
            views.append(SettingsUI.horizontal([hint, SettingsUI.vertical([
                SettingsUI.text("从数字 1 左侧的键开始", size: 13, weight: .semibold),
                SettingsUI.text("自动映射使用这个物理按键，再依次使用 1～0。键面字符会随键盘布局变化。", size: 11, secondary: true)
            ], spacing: 5)], spacing: 18))
        }
        views.append(SettingsUI.group([
            SettingsUI.text("再按一次，隐藏前台应用", size: 13, weight: .semibold),
            SettingsUI.text("应用在前台且有可见窗口时，再按同一组键即可隐藏；再按则显示。", size: 12, secondary: true),
            SettingsUI.separator(),
            SettingsUI.text("你随时可以暂停", size: 13, weight: .semibold),
            SettingsUI.text("窗口右上角的开关或菜单栏都能暂停。关闭设置窗口后，DockKeys 会继续在后台运行。", size: 12, secondary: true)
        ], spacing: 8))
        if let notice {
            let warning = SettingsUI.text(notice, size: 12); warning.textColor = .systemOrange
            warning.setAccessibilityIdentifier("onboarding.notice"); views.append(warning)
        }
        views.append(SettingsUI.text(enabled ? (running ? "快捷键已启用，你可以直接按上方组合键使用。" : "当前快捷键未生效，请到设置中检查并恢复。") : "启用后，这些组合键会由 DockKeys 接管，可能影响浏览器切换标签页等操作。你可以先到设置中更换修饰键。", size: 12, secondary: true))
        let primary = ActionButton(enabled ? "完成引导" : "启用快捷键") { onEnable() }
        primary.setAccessibilityIdentifier("onboarding.enable")
        primary.isEnabled = enabled || canEnable; primary.bezelColor = .controlAccentColor
        primary.keyEquivalent = "\r"
        let skip = ActionButton(enabled ? "查看设置" : "先看看设置") { onSkip() }
        skip.setAccessibilityIdentifier("onboarding.skip")
        let actions = SettingsUI.horizontal([SettingsUI.text("完全免费，无使用期限", size: 11, secondary: true), SettingsUI.spacer(), skip, primary])
        let content = SettingsUI.vertical(views, spacing: 20)
        content.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedDocumentView(); document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(content)
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.drawsBackground = false; scroll.borderType = .noBorder; scroll.documentView = document
        NSLayoutConstraint.activate([document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            content.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 2),
            content.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -2),
            content.topAnchor.constraint(equalTo: document.topAnchor, constant: 8),
            content.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -16)])
        let body = SettingsUI.vertical([scroll, SettingsUI.separator(), actions], spacing: 14)
        body.translatesAutoresizingMaskIntoConstraints = false; addSubview(body)
        NSLayoutConstraint.activate([body.leadingAnchor.constraint(equalTo: leadingAnchor), body.trailingAnchor.constraint(equalTo: trailingAnchor), body.topAnchor.constraint(equalTo: topAnchor), body.bottomAnchor.constraint(equalTo: bottomAnchor), scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 200)])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// The first automatic key is identified by physical position, not a specific printed glyph.
private final class PhysicalKeyHintView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        widthAnchor.constraint(equalToConstant: 166).isActive = true
        heightAnchor.constraint(equalToConstant: 48).isActive = true
        setAccessibilityLabel("自动映射首键位于数字 1 左侧")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func draw(_ dirtyRect: NSRect) {
        for (index, text) in [KeyLabels.key(DockMapping.keyCodes[0]), "1", "2"].enumerated() {
            let rect = NSRect(x: CGFloat(index * 55), y: 3, width: 48, height: 42)
            let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
            (index == 0 ? NSColor.controlAccentColor : .controlBackgroundColor).setFill(); path.fill()
            NSColor.separatorColor.setStroke(); path.stroke()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 18, weight: .medium), .foregroundColor: index == 0 ? NSColor.white : .secondaryLabelColor]
            let size = (text as NSString).size(withAttributes: attrs)
            (text as NSString).draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attrs)
        }
    }
}
