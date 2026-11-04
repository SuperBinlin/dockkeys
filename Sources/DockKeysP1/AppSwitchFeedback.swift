import AppKit

/// A passive HUD: it never activates DockKeys or takes input from the target app.
final class AppSwitchFeedback {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    let panel: NSPanel
    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private var dismissal: DispatchWorkItem?
    private var generation = UUID()

    init() {
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 168, height: 184),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.level = .floating
        panel.hidesOnDeactivate = false; panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isExcludedFromWindowsMenu = true
        let surface = NSVisualEffectView(frame: panel.contentView!.bounds)
        surface.material = .hudWindow; surface.blendingMode = .behindWindow; surface.state = .active
        // The material is composited behind the window; a CALayer clip alone does
        // not define its shape. AppKit also uses this mask for the window shadow.
        surface.maskImage = NSImage(size: surface.bounds.size, flipped: false) { rect in
            NSColor.white.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 24, yRadius: 24).fill()
            return true
        }
        panel.contentView = surface
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.frame = NSRect(x: 28, y: 48, width: 112, height: 112)
        name.frame = NSRect(x: 12, y: 17, width: 144, height: 20)
        name.alignment = .center; name.font = .systemFont(ofSize: 12, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        surface.addSubview(icon); surface.addSubview(name)
    }

    func show(name: String, icon: NSImage, on screen: NSScreen) {
        dismiss()
        self.icon.image = icon; self.icon.setAccessibilityLabel(name)
        self.name.stringValue = name
        let visible = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.midX - panel.frame.width / 2,
                                     y: visible.minY + visible.height * 0.18))
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        let token = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == token else { return }
            let steps = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 6
            for step in 1...steps {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.03) { [weak self] in
                    guard let self, self.generation == token else { return }
                    self.panel.alphaValue = 1 - Double(step) / Double(steps)
                    if step == steps { self.panel.orderOut(nil) }
                }
            }
        }
        dismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: work)
    }

    func dismiss() {
        generation = UUID(); dismissal?.cancel(); dismissal = nil
        panel.orderOut(nil)
    }
}
