import Foundation
import Testing
import DockKeysCore
@testable import DockKeys

private func fixture() throws -> (URL, URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = root.appendingPathComponent("Original.app")
    let contents = app.appendingPathComponent("Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let data = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "test.dockkeys.\(UUID().uuidString)"], format: .binary, options: 0)
    try data.write(to: contents.appendingPathComponent("Info.plist"))
    return (root, app)
}

@Test("A security-scoped bookmark locates the original application after a directory move")
func movedApplication() throws {
    let (root, app) = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = try #require(ApplicationIdentity.bundleIdentifier(at: app))
    // Exercises security-scoped relocation outside the app sandbox; NSOpenPanel authorization still needs UI validation.
    let bookmark = try app.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil)
    let reference = ApplicationReference(bundleID: id, path: app.path, name: "Original", bookmark: bookmark)
    let destination = root.appendingPathComponent("Moved.app")
    try FileManager.default.moveItem(at: app, to: destination)
    let resolved = try AppResolver.resolve(reference)
    #expect(resolved.url.resolvingSymlinksInPath().path == destination.resolvingSymlinksInPath().path)
}

@Test("Missing or replaced targets never resolve by display name; reselecting repairs the reference")
func missingAndReplacedApplication() throws {
    let (root, app) = try fixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = try #require(ApplicationIdentity.bundleIdentifier(at: app))
    let reference = ApplicationReference(bundleID: id, path: app.path, name: "Original", bookmark: Data("invalid bookmark".utf8))
    #expect(try AppResolver.resolve(reference).url.path == app.path)
    let info = app.appendingPathComponent("Contents/Info.plist")
    let replacementID = "test.replacement.\(UUID().uuidString)"
    try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": replacementID], format: .binary, options: 0).write(to: info)
    #expect(throws: AppFailure.self) { try AppResolver.resolve(reference) }
    let reselected = ApplicationReference(bundleID: replacementID, path: app.path, name: "Original")
    #expect(try AppResolver.resolve(reselected).url.path == app.path)
    try FileManager.default.removeItem(at: app)
    #expect(throws: AppFailure.self) { try AppResolver.resolve(reselected) }
}
