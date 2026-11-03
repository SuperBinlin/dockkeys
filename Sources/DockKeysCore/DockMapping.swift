import Foundation

public struct DockApp: Equatable, Sendable {
    public let name: String
    public let path: String
    public init(name: String, path: String) { self.name = name; self.path = path }
}

public enum DockMapping {
    // Physical ANSI key codes; display glyph translation is a separate P0 validation item.
    public static let keyCodes: [UInt32] = [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29]
    public static let labels = ["`", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    public static func applications(from items: [[String: Any]]) -> [DockApp] {
        // Finder is a system-fixed Dock item, absent from persistent-apps itself.
        var apps = [DockApp(name: "Finder", path: "/System/Library/CoreServices/Finder.app")]
        for item in items {
            guard item["tile-type"] as? String == "file-tile",
                  let tile = item["tile-data"] as? [String: Any],
                  let file = tile["file-data"] as? [String: Any],
                  let value = file["_CFURLString"] as? String,
                  let url = URL(string: value), url.isFileURL,
                  url.pathExtension.lowercased() == "app",
                  !apps.contains(where: { $0.path == url.path }) else { continue }
            apps.append(DockApp(name: tile["file-label"] as? String ?? url.deletingPathExtension().lastPathComponent, path: url.path))
        }
        return apps
    }
}
