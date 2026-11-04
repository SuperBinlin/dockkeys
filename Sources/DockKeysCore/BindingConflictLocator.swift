import Foundation

/// Diagnostic locations only. BindingPlanner remains the authority for accepting a profile.
public struct BindingConflict: Equatable, Sendable {
    public let shortcut: Shortcut
    public let automaticPositions: [Int]
    public let manualIDs: [UUID]
    public let owners: [String]
}

public enum BindingConflictLocator {
    public static func conflicts(in configuration: Configuration, automaticApps: [ApplicationReference]) -> [BindingConflict] {
        struct Owner { let position: Int?; let id: UUID?; let name: String }
        var order: [Shortcut] = []
        var owners: [Shortcut: [Owner]] = [:]
        func add(_ key: Shortcut, _ owner: Owner) {
            if owners[key] == nil { order.append(key) }
            owners[key, default: []].append(owner)
        }
        if configuration.automaticEnabled {
            for (position, app) in automaticApps.prefix(DockMapping.keyCodes.count).enumerated() where !configuration.disabledPositions.contains(position) {
                add(Shortcut(keyCode: DockMapping.keyCodes[position], modifiers: configuration.automaticModifiers),
                    Owner(position: position, id: nil, name: L10n.tr("Dock position %ld (%@)", position + 1, app.name)))
            }
        }
        for entry in configuration.manual where entry.enabled {
            add(entry.shortcut, Owner(position: nil, id: entry.id, name: L10n.tr("Manual: %@", entry.application.name)))
        }
        return order.compactMap { key in
            guard let group = owners[key], group.count > 1 else { return nil }
            return BindingConflict(shortcut: key, automaticPositions: group.compactMap(\.position),
                manualIDs: group.compactMap(\.id), owners: group.map(\.name))
        }
    }
}
