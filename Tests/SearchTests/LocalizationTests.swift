import XCTest
@testable import Search

@MainActor
final class LocalizationTests: XCTestCase {
    private func strings() throws -> [String: String] {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/id.lproj/Localizable.strings")
        let data = try Data(contentsOf: source)
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }

    func testIndonesianSettingsAndCommands() throws {
        let catalog = try strings()
        let commands = Command.all.map { command in
            command.title.replacingOccurrences(of: #"^(Space|Profile) [1-9]$"#, with: "$1 %@", options: .regularExpression)
        }
        let labels = SettingsIndex.items.flatMap { [$0.title, $0.detail, $0.more ?? ""] }
            + SettingsIndex.groups.map(\.title) + SettingsPanel.Page.allCases.map(\.title)
            + AddressCommand.allCases.flatMap(\.aliases) + commands
        let missing = Set(labels.filter { !$0.isEmpty && catalog[$0, default: ""].isEmpty })
        XCTAssertEqual(missing.sorted(), [])
        XCTAssertEqual(catalog["Settings"], "Pengaturan")
        XCTAssertEqual(catalog["Open Canvas"], "Buka Kanvas")
        XCTAssertEqual(catalog["Open Terminal"], "Buka Terminal")
    }

    func testTranslatedFormatKeepsValuesIntact() throws {
        for (key, value) in try strings() {
            for marker in ["%@", "%lld", "%s"] {
                XCTAssertEqual(key.components(separatedBy: marker).count,
                               value.components(separatedBy: marker).count, key)
            }
        }
        XCTAssertEqual(AppLocalization.format("%@ • %@ • 100%", "Home %@", "https://example.com/a%20b"),
                       "Home %@ • https://example.com/a%20b • 100%")
    }
}
