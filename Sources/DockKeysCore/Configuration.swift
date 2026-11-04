import Foundation

public struct Shortcut: Codable, Hashable, Sendable {
    public static let command: UInt32 = 1
    public static let option: UInt32 = 2
    public static let control: UInt32 = 4
    public static let shift: UInt32 = 8
    public var keyCode: UInt32
    public var modifiers: UInt32
    public init(keyCode: UInt32, modifiers: UInt32) { self.keyCode = keyCode; self.modifiers = modifiers }
    public var isValid: Bool { keyCode < 128 && modifiers > 0 && modifiers & ~15 == 0 }
    public var isReservedByDockKeys: Bool {
        modifiers == Self.command && [12, 13, 43, 48, 49].contains(keyCode) // Q,W,comma,Tab,Space
    }
}

public struct ApplicationReference: Codable, Equatable, Sendable {
    public var bundleID: String
    public var path: String
    public var name: String
    public var bookmark: Data?
    public init(bundleID: String, path: String, name: String, bookmark: Data? = nil) {
        self.bundleID = bundleID; self.path = path; self.name = name; self.bookmark = bookmark
    }
}

public struct ManualBinding: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var application: ApplicationReference
    public var shortcut: Shortcut
    public var enabled: Bool
    public init(id: UUID = UUID(), application: ApplicationReference, shortcut: Shortcut, enabled: Bool = true) {
        self.id = id; self.application = application; self.shortcut = shortcut; self.enabled = enabled
    }
}

public struct Configuration: Codable, Equatable, Sendable {
    public var schemaVersion = 1
    public var enabled = false
    public var automaticEnabled = true
    public var automaticModifiers = Shortcut.command
    public var disabledPositions: Set<Int> = []
    public var manual: [ManualBinding] = []
    public var showMenuBarIcon = true
    public init() {}
}

public struct PlannedBinding: Equatable, Sendable {
    public let shortcut: Shortcut
    public let application: ApplicationReference
    public let label: String
    public init(shortcut: Shortcut, application: ApplicationReference, label: String) {
        self.shortcut = shortcut; self.application = application; self.label = label
    }
}

public enum ConfigurationError: Error, LocalizedError {
    case invalidData
    case unsupportedVersion(Int)
    case invalidShortcut(String)
    case conflict(String, String)
    case invalidApplication(String)
    case duplicateID
    public var errorDescription: String? {
        switch self {
        case .invalidData: return L10n.tr("The settings file is invalid. The original was kept. Back up and reset it.")
        case .unsupportedVersion(let version): return L10n.tr("Settings version %ld is not supported. The original file was kept.", version)
        case .invalidShortcut(let name): return L10n.tr("%@: the shortcut is invalid or reserved for system or settings actions.", name)
        case .conflict(let a, let b): return L10n.tr("Shortcut conflict: %@ and %@. Disable one binding or choose a different shortcut.", a, b)
        case .invalidApplication(let name): return L10n.tr("Invalid app identity: %@", name)
        case .duplicateID: return L10n.tr("The settings contain duplicate binding IDs.")
        }
    }
}

public enum BindingPlanner {
    /// A pause-only change must remain available after an external Dock conflict.
    /// All other edits still validate the complete proposed profile.
    public static func planTransition(from previous: Configuration, to next: Configuration, automaticApps: [ApplicationReference]) throws -> [PlannedBinding] {
        var paused = previous
        paused.enabled = false
        if previous.enabled && !next.enabled && next == paused { return [] }
        return try plan(next, automaticApps: automaticApps)
    }

    public static func plan(_ configuration: Configuration, automaticApps: [ApplicationReference]) throws -> [PlannedBinding] {
        guard configuration.schemaVersion == 1 else { throw ConfigurationError.unsupportedVersion(configuration.schemaVersion) }
        guard configuration.automaticModifiers > 0, configuration.automaticModifiers & ~15 == 0 else {
            throw ConfigurationError.invalidShortcut(L10n.tr("Automatic mode"))
        }
        guard Set(configuration.manual.map(\.id)).count == configuration.manual.count else { throw ConfigurationError.duplicateID }
        var result: [PlannedBinding] = []
        if configuration.automaticEnabled {
            for (position, app) in automaticApps.prefix(DockMapping.keyCodes.count).enumerated() where !configuration.disabledPositions.contains(position) {
                result.append(PlannedBinding(shortcut: Shortcut(keyCode: DockMapping.keyCodes[position], modifiers: configuration.automaticModifiers), application: app, label: L10n.tr("Dock position %ld (%@)", position + 1, app.name)))
            }
        }
        for entry in configuration.manual {
            guard !entry.application.bundleID.isEmpty, entry.application.path.hasPrefix("/") else {
                throw ConfigurationError.invalidApplication(entry.application.name)
            }
            guard entry.shortcut.isValid, !entry.shortcut.isReservedByDockKeys else {
                throw ConfigurationError.invalidShortcut(entry.application.name)
            }
            if entry.enabled { result.append(PlannedBinding(shortcut: entry.shortcut, application: entry.application, label: L10n.tr("Manual: %@", entry.application.name))) }
        }
        var owners: [Shortcut: String] = [:]
        for item in result {
            guard item.shortcut.isValid, !item.shortcut.isReservedByDockKeys else { throw ConfigurationError.invalidShortcut(item.label) }
            if let previous = owners[item.shortcut] { throw ConfigurationError.conflict(previous, item.label) }
            owners[item.shortcut] = item.label
        }
        return result
    }
}

public struct ConfigurationStore {
    public let url: URL
    public init(url: URL) { self.url = url }
    public func load() throws -> Configuration {
        guard FileManager.default.fileExists(atPath: url.path) else { return Configuration() }
        let data = try Data(contentsOf: url)
        let value: Configuration
        do { value = try JSONDecoder().decode(Configuration.self, from: data) }
        catch is DecodingError { throw ConfigurationError.invalidData }
        _ = try BindingPlanner.plan(value, automaticApps: [])
        return value
    }
    public func save(_ configuration: Configuration) throws {
        _ = try BindingPlanner.plan(configuration, automaticApps: [])
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(configuration).write(to: url, options: .atomic)
    }
    public func backupAndReset() throws {
        if FileManager.default.fileExists(atPath: url.path) {
            let backup = url.deletingLastPathComponent().appendingPathComponent("configuration-backup-\(UUID().uuidString).json")
            try FileManager.default.copyItem(at: url, to: backup)
        }
        try save(Configuration())
    }
}
