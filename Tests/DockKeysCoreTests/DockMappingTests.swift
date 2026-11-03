import Testing
@testable import DockKeysCore

private func tile(_ path: String, name: String = "Sample") -> [String: Any] {
    ["tile-type": "file-tile", "tile-data": ["file-label": name, "file-data": ["_CFURLString": path]]]
}

@Test("Reordering fixed apps changes positions without assigning Finder a special key")
func followsOrder() {
    let a = tile("file:///Applications/A.app/", name: "A")
    let b = tile("file:///Applications/B.app/", name: "B")
    #expect(DockMapping.applications(from: [a,b]).map(\.name) == ["Finder", "A", "B"])
    #expect(DockMapping.applications(from: [b,a]).map(\.name) == ["Finder", "B", "A"])
}

@Test("Malformed, folder and non-file URL tiles do not shift app positions")
func rejectsNonApplications() {
    let items: [[String: Any]] = [[:], tile("file:///Users/example/Documents/"), tile("https://example.com/A.app"), ["tile-type": "directory-tile"], tile("file:///Applications/Valid.app/")]
    #expect(DockMapping.applications(from: items).map(\.name) == ["Finder", "Sample"])
}

@Test("Duplicate Finder and repeated paths consume no extra position")
func deduplicates() {
    let a = tile("file:///Applications/A.app/")
    #expect(DockMapping.applications(from: [tile("file:///System/Library/CoreServices/Finder.app/"), a,a]).count == 2)
}

@Test("Escaped and non-Latin paths remain usable file paths")
func escapedPaths() {
    let result = DockMapping.applications(from: [tile("file:///Applications/My%20App.app/", name: "我的应用")])
    #expect(result.last?.path == "/Applications/My App.app")
    #expect(result.last?.name == "我的应用")
}

@Test("Eleven unique physical keys cover grave then 1 through 0")
func physicalKeys() {
    #expect(DockMapping.keyCodes.count == 11)
    #expect(Set(DockMapping.keyCodes).count == 11)
    #expect(DockMapping.keyCodes.first == 50)
    #expect(DockMapping.labels.last == "0")
}
