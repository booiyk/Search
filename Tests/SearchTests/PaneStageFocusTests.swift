import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Overlay pages belong to a split pane even though their AppKit views
/// are siblings of PaneStage. Dispatch clicks through the application's
/// local monitors, keeping the original event available to the content.
@MainActor
final class PaneStageFocusTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    func testOverlayPageFocusesForEveryMouseButtonAndReceivesTheClick() async throws {
        let left = Tab(bench: true), right = Tab(bench: true)
        let stage = PaneStage(frame: CGRect(x: 0, y: 0, width: 1000, height: 500))
        let split = TabSplit(left: left.id, right: right.id)
        stage.show([left, right], split: split, focused: left.id)
        let window = makeWindow(stage)
        defer { window.close() }
        stage.layoutSubtreeIfNeeded()
        let probe = MouseProbe()
        let host = NSHostingView(rootView: PanePageView(tab: right.id) { Probe(view: probe) })
        host.frame = try paneFrame(1, in: stage)
        try XCTUnwrap(window.contentView).addSubview(host)
        host.layoutSubtreeIfNeeded()
        var focused: [UUID] = []
        stage.onFocus = { focused.append($0.id) }
        let point = host.convert(CGPoint(x: host.bounds.midX, y: host.bounds.midY), to: nil)
        XCTAssertTrue(window.contentView?.hitTest(point) === probe)
        XCTAssertFalse(probe.isDescendant(of: stage))

        for type in [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
            try await click(type, at: point, in: window)
            XCTAssertEqual(focused.last, right.id)
        }
        XCTAssertEqual(focused, [right.id, right.id, right.id])
        XCTAssertEqual(probe.received, [.leftMouseDown, .rightMouseDown, .otherMouseDown])
    }

    func testUnrelatedOverlayAbovePageKeepsFocusWhereItWas() async throws {
        let left = Tab(bench: true), right = Tab(bench: true)
        let stage = PaneStage(frame: CGRect(x: 0, y: 0, width: 1000, height: 500))
        stage.show([left, right], split: TabSplit(left: left.id, right: right.id), focused: left.id)
        let window = makeWindow(stage)
        defer { window.close() }
        stage.layoutSubtreeIfNeeded()
        let host = NSHostingView(rootView: PanePageView(tab: right.id) { Color.black })
        host.frame = try paneFrame(1, in: stage)
        let content = try XCTUnwrap(window.contentView)
        content.addSubview(host)
        let panel = MouseProbe(frame: host.frame)
        content.addSubview(panel)
        var focused: [UUID] = []
        stage.onFocus = { focused.append($0.id) }
        try await click(.leftMouseDown, at: panel.convert(CGPoint(x: 30, y: 30), to: nil), in: window)
        XCTAssertTrue(focused.isEmpty)
        XCTAssertEqual(panel.received, [.leftMouseDown])
    }

    func testOverlayForAnotherTabCannotFocusThePaneUnderneath() async throws {
        let left = Tab(bench: true), right = Tab(bench: true)
        let stage = PaneStage(frame: CGRect(x: 0, y: 0, width: 1000, height: 500))
        stage.show([left, right], split: TabSplit(left: left.id, right: right.id), focused: left.id)
        let window = makeWindow(stage)
        defer { window.close() }
        stage.layoutSubtreeIfNeeded()
        let probe = MouseProbe()
        let host = NSHostingView(rootView: PanePageView(tab: left.id) { Probe(view: probe) })
        host.frame = try paneFrame(1, in: stage)
        try XCTUnwrap(window.contentView).addSubview(host)
        host.layoutSubtreeIfNeeded()
        var focused: [UUID] = []
        stage.onFocus = { focused.append($0.id) }
        try await click(.leftMouseDown, at: host.convert(CGPoint(x: 30, y: 30), to: nil), in: window)
        XCTAssertTrue(focused.isEmpty)
        XCTAssertEqual(probe.received, [.leftMouseDown])
    }

    func testCanvasPageInSplitStageCanTakeAndReturnFocus() async throws {
        try await assertNativePageFocus(terminal: false)
    }

    func testTerminalPageInSplitStageCanTakeAndReturnFocus() async throws {
        try await assertNativePageFocus(terminal: true)
    }

    private func assertNativePageFocus(terminal: Bool) async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        let prefs = browser.prefs
        let saved = (prefs.splitView, prefs.usesTabGroups, prefs.splitControls)
        prefs.splitView = true
        prefs.usesTabGroups = false
        prefs.splitControls = false
        let left = browser.newTab()
        left.restore(url: URL(string: "about:blank#left")!, title: "Left")
        let right = browser.newTab()
        let name = "pane-focus-" + UUID().uuidString.lowercased()
        if terminal {
            XCTAssertTrue(right.openTerminal(session: name, directory: NSTemporaryDirectory()))
        } else {
            XCTAssertTrue(right.openCanvas(id: name))
        }
        defer {
            browser.closeAll()
            if terminal { TerminalSession.killSession(name) }
            prefs.splitView = saved.0
            prefs.usesTabGroups = saved.1
            prefs.splitControls = saved.2
        }
        browser.pair(right, with: left, onLeft: false)
        browser.focusPane(left)
        browser.editing = false
        XCTAssertEqual(browser.activeSplit?.tabs, [left.id, right.id])
        let host = NSHostingView(rootView: SplitStage(browser: browser, aheadDrawn: browser.aheadDrawn))
        let window = makeWindow(host)
        browser.window = window
        defer { window.contentView = nil; window.close() }
        try await Task.sleep(for: .milliseconds(350))
        host.layoutSubtreeIfNeeded()
        let stage = try XCTUnwrap(descendant(PaneStage.self, in: host))
        stage.layoutSubtreeIfNeeded()
        let rightFrame = try paneFrame(1, in: stage)
        // Empty canvas away from its controls, or the terminal's text area.
        let point = stage.convert(CGPoint(x: rightFrame.minX + 50, y: rightFrame.minY + 100), to: nil)
        let hit = try XCTUnwrap(window.contentView?.hitTest(point))
        XCTAssertFalse(hit.isDescendant(of: stage), "the page is in the SwiftUI overlay")
        XCTAssertEqual(browser.activeID, left.id)
        try await click(.leftMouseDown, at: point, in: window)
        XCTAssertEqual(browser.activeID, right.id)
        if let terminal = right.terminal {
            XCTAssertTrue(window.firstResponder === terminal.view, "the terminal keeps the keyboard")
        }

        let leftFrame = try paneFrame(0, in: stage)
        try await click(.leftMouseDown, at: stage.convert(
            CGPoint(x: leftFrame.midX, y: leftFrame.midY), to: nil), in: window)
        XCTAssertEqual(browser.activeID, left.id, "WebKit panes still receive focus")
    }

    private func makeWindow(_ view: NSView) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 1000, height: 500),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 1000, height: 500))
        window.contentView = content
        view.frame = content.bounds
        content.addSubview(view)
        window.orderFrontRegardless()
        return window
    }

    private func paneFrame(_ index: Int, in stage: PaneStage) throws -> CGRect {
        let slots = stage.subviews.compactMap { $0 as? StageView }
        let slot = try XCTUnwrap(slots.dropFirst(index).first)
        XCTAssertFalse(slot.isHidden)
        XCTAssertGreaterThan(slot.frame.width, 0)
        return slot.frame
    }

    private func click(_ type: NSEvent.EventType, at point: CGPoint, in window: NSWindow) async throws {
        let up: NSEvent.EventType = type == .rightMouseDown ? .rightMouseUp
            : type == .otherMouseDown ? .otherMouseUp : .leftMouseUp
        for eventType in [type, up] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: eventType, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: eventType == type ? 1 : 0))
            NSApp.sendEvent(event)
        }
        try await Task.sleep(for: .milliseconds(100))
    }

    private func descendant<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        if let found = view as? V { return found }
        return view.subviews.compactMap { descendant(type, in: $0) }.first
    }

    private struct Probe: NSViewRepresentable {
        let view: MouseProbe
        func makeNSView(context: Context) -> MouseProbe { view }
        func updateNSView(_ view: MouseProbe, context: Context) {}
    }

    private final class MouseProbe: NSView {
        var received: [NSEvent.EventType] = []
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { received.append(event.type) }
        override func rightMouseDown(with event: NSEvent) { received.append(event.type) }
        override func otherMouseDown(with event: NSEvent) { received.append(event.type) }
    }
}
