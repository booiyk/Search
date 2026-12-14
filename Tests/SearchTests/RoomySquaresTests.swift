import XCTest
@testable import Search

/// Tab row size (Compact/Regular/Roomier) › Bigger pinned squares (idea
/// 1484): on by default, so the pinned tiles grow at Roomier; off, Roomier
/// tiles keep the regular height.
@MainActor
final class RoomySquaresTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testSquareForDensityAndSquares() {
        XCTAssertEqual(SideBar.square(.compact, squares: false), 40)
        XCTAssertEqual(SideBar.square(.compact, squares: true), 40)
        XCTAssertEqual(SideBar.square(.regular, squares: false), 48)
        XCTAssertEqual(SideBar.square(.regular, squares: true), 48)
        XCTAssertEqual(SideBar.square(.roomy, squares: false), 48)
        XCTAssertEqual(SideBar.square(.roomy, squares: true), 56)
        // The classic squares, with Pinned tiles off.
        XCTAssertEqual(SideBar.classicSquare(.compact), 34)
        XCTAssertEqual(SideBar.classicSquare(.regular), 34)
        XCTAssertEqual(SideBar.classicSquare(.roomy, squares: false), 34)
        XCTAssertEqual(SideBar.classicSquare(.roomy, squares: true), 44)
    }

    func testDensitySizes() {
        let savedDensity = Store.settings.object(forKey: "sidebar.density")
        defer {
            if let savedDensity { Store.settings.set(savedDensity, forKey: "sidebar.density") }
            else { Store.settings.removeObject(forKey: "sidebar.density") }
        }
        let prefs = Preferences()
        let was = (prefs.sidebar, prefs.sideIcons, prefs.tabDensity)
        defer { (prefs.sidebar, prefs.sideIcons, prefs.tabDensity) = was }
        prefs.sidebar = true
        prefs.sideIcons = false
        for (density, row, title, mark) in [(TabDensity.compact, 24.0, 11.5, 13.0),
                                            (.regular, 28, 12.5, 15),
                                            (.roomy, 36, 14, 17)] {
            prefs.tabDensity = density
            XCTAssertEqual(prefs.sideRow, row, "\(density)")
            XCTAssertEqual(prefs.sideTitle, title, "\(density)")
            XCTAssertEqual(prefs.sideMark, mark, "\(density)")
            XCTAssertEqual(prefs.roomyTabs, density == .roomy, "\(density)")
        }
        // The old bool speaks density: on is Roomier, off is Regular.
        prefs.roomyTabs = true
        XCTAssertEqual(prefs.tabDensity, .roomy)
        prefs.tabDensity = .compact
        prefs.roomyTabs = false
        XCTAssertEqual(prefs.tabDensity, .regular)
    }

    func testLegacyRoomyLineMigratesOnce() {
        let keys = ["sidebar.roomy", "sidebar.density"]
        let saved = Dictionary(uniqueKeysWithValues: keys.map { ($0, Store.settings.object(forKey: $0)) })
        defer {
            for (key, value) in saved {
                if let value { Store.settings.set(value, forKey: key) } else { Store.settings.removeObject(forKey: key) }
            }
        }
        keys.forEach(Store.settings.removeObject)
        Store.settings.set(true, forKey: "sidebar.roomy")
        XCTAssertEqual(Preferences().tabDensity, .roomy)
        XCTAssertEqual(Store.settings.string(forKey: "sidebar.density"), "roomy")
        XCTAssertNil(Store.settings.object(forKey: "sidebar.roomy"), "taken away once migrated")
        keys.forEach(Store.settings.removeObject)
        Store.settings.set(false, forKey: "sidebar.roomy")
        XCTAssertEqual(Preferences().tabDensity, .regular)
        keys.forEach(Store.settings.removeObject)
        XCTAssertEqual(Preferences().tabDensity, .regular, "nothing written: Regular")
    }

    func testThePrefsGiveTheSquare() {
        let keys = ["sidebar.roomy", "sidebar.density", "sidebar.roomy.squares", "sidebar.pinTiles"]
        let saved = Dictionary(uniqueKeysWithValues: keys.map { ($0, Store.settings.object(forKey: $0)) })
        defer {
            for (key, value) in saved {
                if let value { Store.settings.set(value, forKey: key) } else { Store.settings.removeObject(forKey: key) }
            }
        }
        keys.forEach(Store.settings.removeObject)
        let prefs = Preferences()
        XCTAssertTrue(prefs.roomySquares, "no line: on")
        XCTAssertTrue(prefs.pinTiles, "tiles on unless turned off")
        XCTAssertNil(Store.settings.object(forKey: "sidebar.roomy.squares"), "nothing written for the default")
        for density in TabDensity.allCases {
            for squares in [false, true] {
                prefs.tabDensity = density
                prefs.roomySquares = squares
                let expected: CGFloat = density == .roomy && squares ? 56 : density == .compact ? 40 : 48
                XCTAssertEqual(prefs.pinSquare, expected, "\(density), squares \(squares)")
            }
        }
        // With the tiles off, the classic squares at every density.
        prefs.pinTiles = false
        for density in TabDensity.allCases {
            for squares in [false, true] {
                prefs.tabDensity = density
                prefs.roomySquares = squares
                XCTAssertEqual(prefs.pinSquare, density == .roomy && squares ? 44 : 34,
                               "classic \(density), squares \(squares)")
            }
        }
        prefs.pinTiles = true
        // Read again from the file, a missing line puts it back on.
        Store.settings.removeObject(forKey: "sidebar.roomy.squares")
        prefs.reread()
        XCTAssertTrue(prefs.roomySquares)
        Store.settings.set(false, forKey: "sidebar.roomy.squares")
        XCTAssertFalse(Preferences().roomySquares)
    }

    func testALineInsideRoomierTabsOnlyWhileItIsOn() throws {
        let line = try XCTUnwrap(SettingsIndex.item("sidebar.roomy.squares"))
        XCTAssertEqual(line.within, "sidebar.roomy")
        XCTAssertFalse(SettingsIndex.drawn.contains { $0.id == line.id }, "a line, not a row")
        XCTAssertTrue(SettingsIndex.find("pinned squares").contains { $0.id == line.id })
        let prefs = Preferences()
        let was = (prefs.sidebar, prefs.sideIcons, prefs.roomyTabs)
        defer { (prefs.sidebar, prefs.sideIcons, prefs.roomyTabs) = was }
        prefs.sidebar = true
        prefs.sideIcons = false
        prefs.roomyTabs = false
        XCTAssertFalse(SettingsIndex.applies(line, prefs))
        let row = try XCTUnwrap(SettingsIndex.item("sidebar.roomy"))
        XCTAssertTrue(SettingsIndex.applies(row, prefs), "the row counts by its own switch")
        prefs.roomyTabs = true
        XCTAssertTrue(SettingsIndex.applies(line, prefs))
    }
}
