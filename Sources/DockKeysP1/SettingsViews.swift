import AppKit
import DockKeysCore

/// Shared native settings layout. Colors follow the current macOS appearance.
final class SettingsSurface: NSView {
    override var wantsUpdateLayer: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.cornerRadius = 10
        }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

enum SettingsUI {
    static func findView(withIdentifier id: String, in root: NSView) -> NSView? {
        if root.accessibilityIdentifier() == id { return root }
        for child in root.subviews {
            if let match = findView(withIdentifier: id, in: child) { return match }
        }
        return nil
    }
    static func text(_ value: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, secondary: Bool = false) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: value)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = secondary ? .secondaryLabelColor : .labelColor
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
    static func vertical(_ views: [NSView], spacing: CGFloat = 12) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = spacing
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }
    static func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }
    static func horizontal(_ views: [NSView], spacing: CGFloat = 12) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal; stack.alignment = .centerY; stack.spacing = spacing
        return stack
    }
    static func separator() -> NSBox {
        let box = NSBox(); box.boxType = .separator
        return box
    }
    static func group(_ views: [NSView], spacing: CGFloat = 12) -> NSView {
        let surface = SettingsSurface()
        let stack = vertical(views, spacing: spacing)
        stack.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: surface.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -14)
        ])
        return surface
    }
    static func heading(_ title: String, detail: String) -> NSView {
        vertical([text(title, size: 19, weight: .semibold), text(detail, secondary: true)], spacing: 6)
    }
    static func keycap(_ value: String) -> NSTextField {
        let label = NSTextField(labelWithString: value)
        label.font = .monospacedSystemFont(ofSize: 14, weight: .medium)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 90).isActive = true
        label.setAccessibilityLabel(L10n.tr("Shortcut %@", value))
        return label
    }
}

/// Page navigation explicitly retains keyboard focus after a mouse selection.
final class SettingsNavigationControl: NSSegmentedControl {
    private var keyboardFocusVisible = false
    override var acceptsFirstResponder: Bool { isEnabled }
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { keyboardFocusVisible = true; needsDisplay = true }
        return accepted
    }
    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { needsDisplay = true }
        return accepted
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        keyboardFocusVisible = false; needsDisplay = true
        super.mouseDown(with: event)
    }
    override func keyDown(with event: NSEvent) {
        keyboardFocusVisible = true; needsDisplay = true
        guard isEnabled, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            super.keyDown(with: event); return
        }
        switch event.keyCode {
        case 123, 124:
            let direction = event.keyCode == 123 ? -1 : 1
            let next = selectedSegment < 0 ? (direction > 0 ? 0 : segmentCount - 1) : selectedSegment + direction
            guard (0..<segmentCount).contains(next), isEnabled(forSegment: next) else { return }
            selectedSegment = next
            sendAction(action, to: target)
        case 36, 49, 76:
            if selectedSegment < 0 { selectedSegment = 0 }
            if selectedSegment >= 0, isEnabled(forSegment: selectedSegment) { sendAction(action, to: target) }
        default: super.keyDown(with: event)
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard keyboardFocusVisible, window?.firstResponder === self, window?.isKeyWindow == true, segmentCount > 0 else { return }
        let segmentWidth = bounds.width / CGFloat(segmentCount)
        let center = bounds.minX + (CGFloat(max(0, selectedSegment)) + 0.5) * segmentWidth
        NSColor.keyboardFocusIndicatorColor.setFill()
        NSBezierPath(roundedRect: NSRect(x: center - 12, y: bounds.minY + 2, width: 24, height: 2), xRadius: 1, yRadius: 1).fill()
    }
}

/// A real button drawn as a physical key; mouse and keyboard activation share the normal NSButton action.
final class ModifierKeyButton: NSButton {
    let symbol: String
    let keyName: String
    var perform: (() -> Void)?
    init(symbol: String, name: String, selected: Bool, width: CGFloat, perform: @escaping () -> Void) {
        self.symbol = symbol; self.keyName = name; self.perform = perform
        super.init(frame: .zero)
        setButtonType(.pushOnPushOff); isBordered = false; title = name + L10n.tr(" modifier"); state = selected ? .on : .off
        focusRingType = .exterior
        target = self; action = #selector(invoke)
        setAccessibilityLabel(name + L10n.tr(" modifier")); toolTip = L10n.tr("Select ") + name + L10n.tr("; you can combine modifier keys")
        widthAnchor.constraint(equalToConstant: width).isActive = true
        heightAnchor.constraint(equalToConstant: 48).isActive = true
        setContentHuggingPriority(.required, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override var acceptsFirstResponder: Bool { isEnabled }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }
    @objc private func invoke() { perform?() }
    override func draw(_ dirtyRect: NSRect) {
        let selected = state == .on
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let face = bounds.insetBy(dx: 2, dy: 4).offsetBy(dx: 0, dy: isHighlighted ? -2 : 1)
        let base = NSBezierPath(roundedRect: face.offsetBy(dx: 0, dy: -3), xRadius: 10, yRadius: 10)
        (selected ? NSColor.controlAccentColor.withAlphaComponent(0.65) : NSColor.separatorColor).setFill(); base.fill()
        let path = NSBezierPath(roundedRect: face, xRadius: 10, yRadius: 10)
        let fill: NSColor = selected ? .controlAccentColor : (dark ? NSColor(white: 0.24, alpha: 1) : .white)
        let end = selected ? NSColor.controlAccentColor.blended(withFraction: 0.14, of: .black)! : fill.blended(withFraction: 0.06, of: .black)!
        NSGradient(starting: fill, ending: end)!.draw(in: path, angle: -90)
        (selected ? NSColor.white.withAlphaComponent(0.28) : NSColor.separatorColor.withAlphaComponent(0.6)).setStroke(); path.lineWidth = 1; path.stroke()
        let ink: NSColor = selected ? .white : .labelColor
        (symbol as NSString).draw(at: NSPoint(x: face.maxX - 26, y: face.maxY - 27), withAttributes: [.font: NSFont.systemFont(ofSize: 20, weight: .medium), .foregroundColor: ink])
        (keyName.lowercased() as NSString).draw(at: NSPoint(x: face.minX + 10, y: face.minY + 8), withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: ink.withAlphaComponent(0.9)])
    }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: 2, dy: 3) }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: 10, yRadius: 10).fill() }
}

final class QuietKeyView: NSView {
    let text: String
    init(_ text: String, width: CGFloat) {
        self.text = text; super.init(frame: .zero)
        widthAnchor.constraint(equalToConstant: width).isActive = true
        heightAnchor.constraint(equalToConstant: 48).isActive = true
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 4), xRadius: 10, yRadius: 10)
        NSColor.quaternaryLabelColor.withAlphaComponent(0.10).setFill(); path.fill()
        NSColor.separatorColor.withAlphaComponent(0.3).setStroke(); path.stroke()
        (text as NSString).draw(at: NSPoint(x: 12, y: 13), withAttributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.tertiaryLabelColor])
    }
}

/// An explanatory drawing using the user's actual Dock icons and current first shortcut.
final class DockJourneyView: NSView {
    let shortcut: String
    let images: [NSImage]
    init(shortcut: String, images: [NSImage]) {
        self.shortcut = shortcut; self.images = images
        super.init(frame: .zero)
        widthAnchor.constraint(equalToConstant: 188).isActive = true
        heightAnchor.constraint(equalToConstant: 136).isActive = true
        setAccessibilityLabel(L10n.tr("Shortcut linked to Dock apps"))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let scale = min(bounds.width / 220, bounds.height / 170)
        let transform = NSAffineTransform()
        transform.translateX(by: bounds.midX - 110 * scale, yBy: bounds.minY)
        transform.scale(by: scale); transform.concat()
        let aura = NSBezierPath(ovalIn: NSRect(x: 22, y: 15, width: 174, height: 150))
        NSColor.controlAccentColor.withAlphaComponent(0.07).setFill(); aura.fill()
        let keyRect = NSRect(x: 37, y: 98, width: 166, height: 58)
        let key = NSBezierPath(roundedRect: keyRect, xRadius: 12, yRadius: 12)
        NSColor.controlBackgroundColor.setFill(); key.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.45).setStroke(); key.lineWidth = 1.5; key.stroke()
        let value = shortcut as NSString
        let baseFont = NSFont.monospacedSystemFont(ofSize: 24, weight: .medium)
        let measured = value.size(withAttributes: [.font: baseFont]).width
        let font = NSFont.monospacedSystemFont(ofSize: min(24, 24 * 146 / max(1, measured)), weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.controlAccentColor]
        let size = value.size(withAttributes: attrs)
        value.draw(at: NSPoint(x: keyRect.midX - size.width / 2, y: keyRect.midY - size.height / 2), withAttributes: attrs)
        let route = NSBezierPath(); route.move(to: NSPoint(x: keyRect.midX, y: keyRect.minY))
        route.curve(to: NSPoint(x: 49, y: 49), controlPoint1: NSPoint(x: 135, y: 65), controlPoint2: NSPoint(x: 49, y: 90))
        route.lineWidth = 2.5; route.lineCapStyle = .round
        NSColor.controlAccentColor.withAlphaComponent(0.6).setStroke(); route.stroke()
        let tray = NSBezierPath(roundedRect: NSRect(x: 12, y: 9, width: 196, height: 58), xRadius: 17, yRadius: 17)
        NSColor.controlAccentColor.withAlphaComponent(0.11).setFill(); tray.fill()
        for (index, image) in images.prefix(3).enumerated() {
            image.draw(in: NSRect(x: CGFloat(29 + index * 58), y: 21, width: 36, height: 36))
        }
    }
}
