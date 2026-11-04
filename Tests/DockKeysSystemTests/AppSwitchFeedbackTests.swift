import AppKit
import Testing
@testable import DockKeys

@Test("Switch feedback cannot take focus and an old dismissal cannot hide a newer app")
@MainActor
func switchFeedbackLifetime() async throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.main)
    let hud = AppSwitchFeedback()
    defer { hud.dismiss() }
    let surface = try #require(hud.panel.contentView as? NSVisualEffectView)
    let mask = try #require(surface.maskImage)
    let data = try #require(mask.tiffRepresentation)
    let bitmap = try #require(NSBitmapImageRep(data: data))
    for point in [(0, 0), (bitmap.pixelsWide - 1, 0), (0, bitmap.pixelsHigh - 1), (bitmap.pixelsWide - 1, bitmap.pixelsHigh - 1)] {
        let color = try #require(bitmap.colorAt(x: point.0, y: point.1))
        #expect(color.alphaComponent == 0)
    }
    let center = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
    #expect(center.alphaComponent == 1)
    let previousKeyWindow = NSApp.keyWindow
    hud.show(name: "Finder", icon: NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app"), on: screen)
    #expect(hud.panel.isVisible)
    #expect(!hud.panel.canBecomeKey && !hud.panel.canBecomeMain)
    #expect(hud.panel.ignoresMouseEvents)
    #expect(NSApp.keyWindow === previousKeyWindow)
    #expect(screen.visibleFrame.contains(hud.panel.frame))
    try await Task.sleep(for: .milliseconds(550))
    hud.show(name: "Notes", icon: NSImage(), on: screen)
    try await Task.sleep(for: .milliseconds(550))
    #expect(hud.panel.isVisible)
    #expect(hud.panel.alphaValue == 1)
    try await Task.sleep(for: .milliseconds(550))
    #expect(!hud.panel.isVisible)
}
