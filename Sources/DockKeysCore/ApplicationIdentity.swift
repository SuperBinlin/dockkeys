import Foundation

public enum ApplicationIdentity {
    /// Read from disk, not Bundle's cached info dictionary: a different application
    /// may have replaced the old path while DockKeys is still running.
    public static func bundleIdentifier(at url: URL) -> String? {
        guard url.isFileURL, url.pathExtension.lowercased() == "app",
              let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let identifier = info["CFBundleIdentifier"] as? String, !identifier.isEmpty else { return nil }
        return identifier
    }
}
