import AppKit
import XCTest
@testable import Search

@MainActor
final class TerminalStyleTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    func testSizesStayReadable() {
        XCTAssertEqual(TerminalStyle.fitted(2), 8)
        XCTAssertEqual(TerminalStyle.fitted(400), 32)
        XCTAssertEqual(TerminalStyle.fitted(.nan), TerminalStyle.usualSize)
    }

    func testAFontThatIsGoneOrNotFixedWidthFallsBackToTheSystems() {
        let system = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        XCTAssertEqual(TerminalStyle(family: "No Such Font", size: 15).font, system)
        XCTAssertEqual(TerminalStyle(family: "Helvetica", size: 15).font, system)
        XCTAssertEqual(TerminalStyle(family: "Menlo", size: 15).font.familyName, "Menlo")
        XCTAssertTrue(TerminalStyle.families.contains("Menlo"))
        XCTAssertFalse(TerminalStyle.families.contains("Helvetica"))
    }

    func testEveryThemeHasSixteenColoursAndReadableText() throws {
        for theme in TerminalTheme.allCases {
            for dark in [true, false] {
                let colours = theme.colours(dark: dark)
                XCTAssertEqual(colours.ansi.count, 16, theme.rawValue)
                XCTAssertGreaterThan(contrast(colours.ink, colours.ground), 4.5, theme.rawValue)
            }
        }
        XCTAssertEqual(TerminalTheme.auto.colours(dark: false).ground, TerminalTheme.light.colours(dark: false).ground)
    }

    func testATerminalWearsItsStyleAndZoomKeysChangeTheSize() throws {
        let prefs = Shared.prefs
        let was = prefs.terminalSize
        defer { prefs.terminalSize = was }
        prefs.terminalSize = 13
        let browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        defer { browser.closeAll(preservingTerminals: false) }
        let tab = browser.newTerminalTab()
        let session = try XCTUnwrap(tab.terminal)
        // The usual look too is put on, not taken as already there.
        session.wear(TerminalStyle())
        XCTAssertEqual(session.view.nativeBackgroundColor, TerminalTheme.dark.colours(dark: true).ground)
        XCTAssertEqual(session.view.nativeForegroundColor, TerminalTheme.dark.colours(dark: true).ink)
        session.wear(TerminalStyle(size: 18, theme: .light))
        XCTAssertEqual(session.view.font.pointSize, 18)
        XCTAssertEqual(session.view.nativeBackgroundColor, TerminalTheme.light.colours(dark: false).ground)
        browser.zoom(by: 1.1)
        XCTAssertEqual(prefs.terminalSize, 14)
        browser.zoom(by: 1 / 1.1)
        browser.zoom(by: 1 / 1.1)
        XCTAssertEqual(prefs.terminalSize, 12)
        browser.resetZoom()
        XCTAssertEqual(prefs.terminalSize, TerminalStyle.usualSize)
        XCTAssertNil(tab.built, "zooming a terminal must not make it a web view")
    }

    func testFindOpensTheTerminalsOwnBar() throws {
        let browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        defer { browser.closeAll(preservingTerminals: false) }
        let session = try XCTUnwrap(browser.newTerminalTab().terminal)
        let before = session.view.subviews.count
        browser.openFind()
        XCTAssertFalse(browser.finding, "the page's find bar stays away")
        XCTAssertEqual(session.view.subviews.count, before + 1)
    }

    private func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        func light(_ colour: NSColor) -> CGFloat {
            let c = colour.usingColorSpace(.sRGB)!
            func part(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * part(c.redComponent) + 0.7152 * part(c.greenComponent) + 0.0722 * part(c.blueComponent)
        }
        let one = light(a), other = light(b)
        return (max(one, other) + 0.05) / (min(one, other) + 0.05)
    }
}
