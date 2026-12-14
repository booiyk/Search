import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Keyboard focus follows the selected terminal, including a terminal
/// that stays mounted while another split pane has the keys.
@MainActor
final class TerminalFocusTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    private var browser: Browser!
    private var window: NSWindow?
    private var sessions: [String] = []
    private var restorePrefs: (() -> Void)?

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let prefs = browser.prefs
        let saved = (prefs.splitView, prefs.usesTabGroups, prefs.splitControls, prefs.floatingNewTab)
        restorePrefs = {
            prefs.splitView = saved.0
            prefs.usesTabGroups = saved.1
            prefs.splitControls = saved.2
            prefs.floatingNewTab = saved.3
        }
        prefs.splitView = true
        prefs.usesTabGroups = false
        prefs.splitControls = false
        prefs.floatingNewTab = false
    }

    override func tearDown() async throws {
        ContentView.forget(browser)
        window?.contentView = nil
        window?.close()
        browser.window = nil
        browser.closeAll()
        Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        for name in sessions { TerminalSession.killSession(name) }
        restorePrefs?()
        window = nil
        browser = nil
        sessions = []
        try await super.tearDown()
    }

    func testKeyboardFollowsMountedTerminalsWhenSwitchingPanes() async throws {
        let left = try terminal(in: XCTUnwrap(browser.active))
        let right = try terminal(in: browser.newTab())
        browser.pair(right, with: left, onLeft: false)
        browser.focusPane(left)
        let window = try await host()
        XCTAssertTrue(window.firstResponder === left.terminal?.view, "only the active terminal gets the keys on mount")

        for _ in 0..<2 {
            browser.focusPane(onLeft: false)
            try await settle()
            XCTAssertTrue(right.terminal?.view.window === window, "the same terminal stays mounted")
            XCTAssertTrue(window.firstResponder === right.terminal?.view, "keyboard shortcut focuses the right terminal")
            browser.focusPane(onLeft: true)
            try await settle()
            XCTAssertTrue(window.firstResponder === left.terminal?.view, "keys return to the left terminal")
        }
    }

    func testSelectingMountedTerminalAfterWebPaneRestoresKeyboard() async throws {
        let web = try XCTUnwrap(browser.active)
        web.restore(url: URL(string: "about:blank#terminal-focus")!, title: "Web")
        let terminal = try terminal(in: browser.newTab())
        browser.pair(terminal, with: web, onLeft: false)
        browser.focusPane(web)
        let window = try await host()
        window.makeFirstResponder(web.web)
        XCTAssertFalse(window.firstResponder === terminal.terminal?.view)

        browser.select(terminal)
        try await settle()
        XCTAssertTrue(window.firstResponder === terminal.terminal?.view)
        browser.focusPane(web)
        try await settle()
        XCTAssertTrue(window.firstResponder === web.built)
        browser.focusPane(terminal)
        try await settle()
        XCTAssertTrue(window.firstResponder === terminal.terminal?.view)
    }

    func testTerminalRegainsKeyboardAfterSelectingAnotherTab() async throws {
        browser.prefs.splitView = false
        let terminal = try terminal(in: XCTUnwrap(browser.active))
        let web = browser.newTab()
        web.restore(url: URL(string: "about:blank#other-tab")!, title: "Web")
        browser.select(terminal)
        let window = try await host()
        XCTAssertTrue(window.firstResponder === terminal.terminal?.view)
        browser.select(web)
        try await settle()
        XCTAssertTrue(window.firstResponder === web.built)
        browser.select(terminal)
        try await settle()
        XCTAssertTrue(window.firstResponder === terminal.terminal?.view)
    }

    func testOmniboxKeepsKeyboardUntilDismissed() async throws {
        let terminal = try terminal(in: XCTUnwrap(browser.active))
        let window = try await host()
        browser.edit(floating: true)
        try await settle()
        let field = try XCTUnwrap(fields(in: XCTUnwrap(window.contentView)).first { $0.currentEditor() != nil })
        XCTAssertTrue(window.firstResponder === field.currentEditor())
        let session = try XCTUnwrap(terminal.terminal)
        session.setTerminalTitle(source: session.view, title: "Updated terminal")
        try await settle()
        XCTAssertTrue(window.firstResponder === field.currentEditor(), "terminal updates leave the omnibox alone")
        browser.dismiss()
        try await settle()
        XCTAssertTrue(window.firstResponder === terminal.terminal?.view, "Escape returns the keys to the terminal")
    }

    func testOrdinaryRedrawDoesNotStealFocusFromAnotherControl() async throws {
        let terminal = try terminal(in: XCTUnwrap(browser.active))
        let window = try await host()
        let field = NSTextField(frame: CGRect(x: 30, y: 30, width: 200, height: 24))
        window.contentView?.addSubview(field)
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor())
        let session = try XCTUnwrap(terminal.terminal)
        session.setTerminalTitle(source: session.view, title: "Redrawn terminal")
        browser.objectWillChange.send()
        try await settle()
        XCTAssertTrue(window.firstResponder === editor, "a redraw is not a new focus request")
    }

    private func terminal(in tab: Search.Tab) throws -> Search.Tab {
        let name = "keyboard-focus-" + UUID().uuidString.lowercased()
        sessions.append(name)
        XCTAssertTrue(tab.openTerminal(session: name, directory: NSTemporaryDirectory()))
        browser.editing = false
        return tab
    }

    private func host() async throws -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 1100, height: 650),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        self.window = window
        browser.window = window
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 1100, height: 650))
        let host = NSHostingView(rootView: ContentView(browser: browser))
        host.frame = content.bounds
        content.addSubview(host)
        window.contentView = content
        try await settle()
        return window
    }

    private func settle() async throws {
        window?.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
    }

    private func fields(in view: NSView) -> [NSTextField] {
        (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap { fields(in: $0) }
    }
}
