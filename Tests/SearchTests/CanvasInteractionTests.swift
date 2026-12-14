import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class CanvasInteractionTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    func testFolderConnectionDragAndDoubleClick() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        defer { browser.closeAll() }
        let key = UUID().uuidString.lowercased()
        let file = Store.file("canvas").appendingPathComponent("canvas-\(key).json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The missing test folder lets a double click reach launch without running an agent.
        let node = CanvasNode(name: "Contoh", path: TestWorld.home.appendingPathComponent(key).path, x: 210, y: 0)
        try JSONEncoder().encode(["folders": [node]]).write(to: file)
        let session = CanvasSession(id: key)
        let host = NSHostingView(rootView: CanvasTabView(session: session, browser: browser))
        let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 960, height: 560),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.contentView = nil; window.close() }
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, clicks: Int = 1) async throws {
            let point = NSPoint(x: x, y: y)
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1))
            window.sendEvent(event)
            try await Task.sleep(for: .milliseconds(40))
        }
        try await send(.leftMouseDown, 594, 280)
        try await send(.leftMouseUp, 594, 280)
        XCTAssertEqual(session.folders.first?.connected, false)
        try await send(.leftMouseDown, 690, 280)
        try await send(.leftMouseDragged, 699, 283)
        try await send(.leftMouseDragged, 725, 295)
        try await send(.leftMouseUp, 725, 295)
        let moved = try XCTUnwrap(CanvasSession(id: key).folders.first)
        XCTAssertFalse(moved.connected)
        XCTAssertEqual(moved.x, 245, accuracy: 1)
        XCTAssertEqual(moved.y, -15, accuracy: 1)
        XCTAssertNil(browser.announcement)
        for clicks in 1...2 {
            try await send(.leftMouseDown, 725, 295, clicks: clicks)
            try await send(.leftMouseUp, 725, 295, clicks: clicks)
        }
        XCTAssertTrue(browser.announcement?.contains(node.name) == true)
    }

    /// At 2x, a drag on screen moves things half as far on the board: the
    /// agent box (its empty header end) and a folder alike.
    func testAgentAndFolderDragsScaleWithZoom() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        defer { browser.closeAll() }
        let key = UUID().uuidString.lowercased()
        let file = Store.file("canvas").appendingPathComponent("canvas-\(key).json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let node = CanvasNode(name: "Contoh", path: TestWorld.home.appendingPathComponent(key).path, x: 210, y: 0)
        try JSONEncoder().encode(["folders": [node]]).write(to: file)
        let session = CanvasSession(id: key)
        session.setZoom(2)
        let host = NSHostingView(rootView: CanvasTabView(session: session, browser: browser))
        let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 960, height: 560),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.contentView = nil; window.close() }
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) async throws {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: type == .leftMouseUp ? 0 : 1))
            window.sendEvent(event)
            try await Task.sleep(for: .milliseconds(40))
        }
        // The agent box's centre is the window's (480, 280); its header's
        // empty end is clear of the agent menu. Dragged (120, 60) on screen.
        try await send(.leftMouseDown, 540, 220)
        try await send(.leftMouseDragged, 600, 250)
        try await send(.leftMouseDragged, 660, 280)
        try await send(.leftMouseUp, 660, 280)
        XCTAssertEqual(session.agentOffset.x, 60, accuracy: 1)
        XCTAssertEqual(session.agentOffset.y, -30, accuracy: 1)
        XCTAssertEqual(CanvasSession(id: key).agentOffset.x, 60, accuracy: 1)
        // The folder's centre at 2x is (900, 280); dragged (40, 20) on screen.
        try await send(.leftMouseDown, 900, 280)
        try await send(.leftMouseDragged, 920, 290)
        try await send(.leftMouseDragged, 940, 300)
        try await send(.leftMouseUp, 940, 300)
        let moved = try XCTUnwrap(session.folders.first)
        XCTAssertEqual(moved.x, 230, accuracy: 1)
        XCTAssertEqual(moved.y, -10, accuracy: 1)
    }
}
