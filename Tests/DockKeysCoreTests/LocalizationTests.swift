import Foundation
import Testing
@testable import DockKeysCore

@Test("System language matching supports regional identifiers, preferred language order and English fallback")
func languageSelection() {
    #expect(InterfaceLanguage.system.resolve(preferredLanguages: ["zh-Hans-CN", "en-US"]) == .simplifiedChinese)
    #expect(InterfaceLanguage.system.resolve(preferredLanguages: ["en_GB", "zh-Hans"]) == .english)
    #expect(InterfaceLanguage.system.resolve(preferredLanguages: ["fr-FR", "zh-Hans"]) == .simplifiedChinese)
    #expect(InterfaceLanguage.system.resolve(preferredLanguages: ["ja-JP"]) == .english)
    #expect(InterfaceLanguage.system.resolve(preferredLanguages: []) == .english)
    #expect(InterfaceLanguage.system.resolve(preferredLanguages: ["zh-Hant-TW"]) == .simplifiedChinese)
    #expect(InterfaceLanguage.english.resolve(preferredLanguages: ["zh-Hans"]) == .english)
    #expect(InterfaceLanguage.simplifiedChinese.resolve(preferredLanguages: ["en-US"]) == .simplifiedChinese)
}

@Test("Both language catalogs contain the same keys and compatible format placeholders")
func translationCatalogParity() throws {
    func catalog(_ language: SupportedLanguage) throws -> [String: String] {
        let url = try #require(L10n.resourceBundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: language.rawValue + ".lproj"))
        return try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: url), options: [], format: nil) as? [String: String])
    }
    let en = try catalog(.english), zh = try catalog(.simplifiedChinese)
    #expect(!en.isEmpty)
    #expect(Set(en.keys) == Set(zh.keys))
    let pattern = try NSRegularExpression(pattern: #"%(?:\d+\$)?(?:ld|d|@)"#)
    func placeholders(_ value: String) -> [String] {
        pattern.matches(in: value, range: NSRange(value.startIndex..., in: value)).map { (value as NSString).substring(with: $0.range) }
    }
    for key in en.keys {
        let english = try #require(en[key]), chinese = try #require(zh[key])
        #expect(!english.isEmpty && !chinese.isEmpty)
        #expect(placeholders(english) == placeholders(chinese), "Format differs: \(key)")
    }
}

@Test("Runtime counts and app names use translated formats without changing dynamic values")
func localizedFormats() {
    #expect(L10n.text("● Running · %ld active", language: .english, arguments: [1]) == "● Running · 1 active")
    #expect(L10n.text("● Running · %ld active", language: .simplifiedChinese, arguments: [11]) == "● 运行中 · 11 个快捷键")
    #expect(L10n.text("Manual: %@", language: .english, arguments: ["备忘录"]) == "Manual: 备忘录")
    #expect(L10n.text("Manual: %@", language: .simplifiedChinese, arguments: ["Notes"]) == "手动：Notes")
}

@Test("Malformed configuration data uses an app-localized error and preserves the original file")
func localizedInvalidConfiguration() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("configuration.json")
    let original = Data("not-json".utf8); try original.write(to: file)
    do {
        _ = try ConfigurationStore(url: file).load()
        Issue.record("Invalid data must not load")
    } catch ConfigurationError.invalidData {
        #expect(try Data(contentsOf: file) == original)
    }
    #expect(L10n.text("The settings file is invalid. The original was kept. Back up and reset it.", language: .simplifiedChinese).contains("原文件已保留"))
}
