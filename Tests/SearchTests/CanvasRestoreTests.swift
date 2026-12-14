import AppKit
import XCTest
@testable import Search

@MainActor
final class CanvasRestoreTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    private var browser: Browser!
    private var restorePrefs: (() -> Void)?

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        browser.record.rows = [:]
        browser.parked = [:]
        browser.tabGroups = []
        browser.newTab()
        let prefs = browser.prefs
        let saved = (prefs.usesTabGroups, prefs.splitView)
        restorePrefs = {
            prefs.usesTabGroups = saved.0
            prefs.splitView = saved.1
        }
        prefs.usesTabGroups = true
        prefs.splitView = true
    }

    override func tearDown() async throws {
        browser.closeAll()
        Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        restorePrefs?()
        browser = nil
        try await super.tearDown()
    }

    func testSessionRoundTripRestoresCanvasDataGroupSelectionAndSplit() throws {
        let web = try XCTUnwrap(browser.active)
        web.restore(url: URL(string: "https://canvas-restore.invalid/")!, title: "Web")
        let canvas = browser.newTab()
        let id = UUID().uuidString.lowercased()
        XCTAssertTrue(canvas.openCanvas(id: id))
        canvas.canvas?.setAgent(.claude)
        canvas.name = "Workspace"
        let group = browser.addTabGroup(containing: web)
        browser.move(canvas, toGroup: group)
        browser.pair(canvas, with: web, onLeft: false)
        browser.focusPane(canvas)
        browser.flushSession()

        let saved = try JSONDecoder().decode(Session.Shape.self, from: JSONEncoder().encode(browser.readRow(browser.spaceID)))
        XCTAssertEqual(saved.tabs.map(\.url), ["https://canvas-restore.invalid/", "x-canvas://\(id)"])
        XCTAssertEqual(saved.active, 1)
        XCTAssertEqual(saved.splits.first?.tabs, [0, 1])
        XCTAssertEqual(saved.splits.first?.focused, 1)
        var record = WindowRecord()
        record.space = browser.spaceID
        record.rows[browser.spaceID.uuidString] = saved
        browser.closeAll()

        let restored = Browser(record: record)
        defer { restored.closeAll() }
        let back = try XCTUnwrap(restored.tabs.first { $0.canvas != nil })
        XCTAssertEqual(back.canvas?.id, id)
        XCTAssertEqual(back.canvas?.agent, .claude)
        XCTAssertEqual(back.name, "Workspace")
        XCTAssertEqual(back.groupID, group)
        XCTAssertEqual(restored.activeID, back.id)
        XCTAssertEqual(restored.split(for: back)?.tabs, restored.tabs.map(\.id))
        XCTAssertNil(back.address)
        XCTAssertNil(back.built, "a restored Canvas must remain a native tab")
    }

    func testReopenClosedCanvasRestoresItsDataNameAndSplit() throws {
        let web = try XCTUnwrap(browser.active)
        web.restore(url: URL(string: "https://canvas-reopen.invalid/")!, title: "Web")
        let canvas = browser.newTab()
        let id = UUID().uuidString.lowercased()
        XCTAssertTrue(canvas.openCanvas(id: id))
        canvas.canvas?.setAgent(.opencode)
        canvas.name = "Agents"
        browser.pair(canvas, with: web, onLeft: false)
        browser.close(canvas)
        XCTAssertEqual(browser.ghosts.last?.url.absoluteString, "x-canvas://\(id)")
        XCTAssertEqual(browser.ghosts.last?.label, "Agents")

        browser.reopen()
        let back = try XCTUnwrap(browser.active)
        XCTAssertEqual(back.canvas?.id, id)
        XCTAssertEqual(back.canvas?.agent, .opencode)
        XCTAssertEqual(back.name, "Agents")
        XCTAssertEqual(browser.split(for: back)?.tabs, [web.id, back.id])
        XCTAssertNil(back.address)
        XCTAssertNil(back.built)
        XCTAssertTrue(browser.ghosts.isEmpty)
    }

    func testBatchReopenRestoresCanvasInOrderAndInFront() throws {
        let web = try XCTUnwrap(browser.active)
        web.restore(url: URL(string: "https://canvas-batch.invalid/")!, title: "Web")
        let first = browser.newTab()
        let firstID = UUID().uuidString.lowercased()
        XCTAssertTrue(first.openCanvas(id: firstID))
        let second = browser.newTab()
        let secondID = UUID().uuidString.lowercased()
        XCTAssertTrue(second.openCanvas(id: secondID))
        second.name = "Second"
        browser.pair(second, with: first, onLeft: false)
        browser.focusPane(second)
        browser.closeTabsBelow(web)
        XCTAssertEqual(browser.ghosts.count, 2)
        XCTAssertEqual(browser.recentlyClosed.count, 1)

        browser.reopen()
        XCTAssertEqual(browser.tabs.compactMap { $0.canvas?.id }, [firstID, secondID])
        let back = try XCTUnwrap(browser.active)
        XCTAssertEqual(back.canvas?.id, secondID)
        XCTAssertEqual(back.name, "Second")
        XCTAssertEqual(browser.split(for: back)?.tabs, browser.tabs.suffix(2).map(\.id))
        XCTAssertTrue(browser.tabs.suffix(2).allSatisfy { $0.built == nil && $0.address == nil })
    }

    func testClosedCanvasCanBeReopenedAfterRestart() throws {
        let canvas = try XCTUnwrap(browser.active)
        let id = UUID().uuidString.lowercased()
        XCTAssertTrue(canvas.openCanvas(id: id))
        browser.close(canvas)
        Disk.drain()
        let record = browser.record
        browser.closeAll()

        let restored = Browser(record: record)
        defer { restored.closeAll() }
        XCTAssertEqual(restored.ghosts.last?.label, "Canvas")
        restored.reopen()
        XCTAssertEqual(restored.active?.canvas?.id, id)
        Disk.drain()
        let again = Browser(record: record)
        defer { again.closeAll() }
        XCTAssertTrue(again.ghosts.isEmpty, "reopening removes the saved closed tab")
    }

    func testPrivateAndBenchCanvasesAreExcludedFromSession() {
        let normal = Tab()
        let privateTab = Tab(shy: true)
        let bench = Tab(bench: true)
        for tab in [normal, privateTab, bench] { XCTAssertTrue(tab.openCanvas()) }
        XCTAssertTrue(browser.kept(normal))
        XCTAssertFalse(browser.kept(privateTab))
        XCTAssertFalse(browser.kept(bench))
        XCTAssertEqual(browser.session([normal, privateTab, bench], active: normal.id).tabs.map(\.url), ["x-canvas://utama"])
    }

    func testOpenCanvasReusesOnlyATabWithTheSamePrivacy() throws {
        let old = browser.prefs.privateTabsInSeparateWindow
        defer { browser.prefs.privateTabsInSeparateWindow = old }
        browser.prefs.privateTabsInSeparateWindow = false
        browser.openCanvasFromMenu()
        let normal = try XCTUnwrap(browser.active)
        XCTAssertNotNil(normal.canvas)
        browser.newShyTab()
        browser.openCanvasFromMenu()
        let hidden = try XCTUnwrap(browser.active)
        XCTAssertTrue(hidden.shy)
        XCTAssertNotNil(hidden.canvas)
        XCTAssertFalse(hidden === normal)
        browser.newShyTab()
        browser.openCanvasFromMenu()
        XCTAssertTrue(browser.active === hidden)
        browser.select(normal)
        browser.openCanvasFromMenu()
        XCTAssertTrue(browser.active === normal)
        XCTAssertEqual(browser.tabs.filter { $0.canvas != nil }.count, 2)
    }

    func testPrivateCanvasDoesNotReadOrChangeTheRegularFile() throws {
        let id = UUID().uuidString.lowercased()
        let file = Store.file("canvas").appendingPathComponent("canvas-\(id).json")
        let hidden = Search.Tab(shy: true)
        XCTAssertTrue(hidden.openCanvas(id: id))
        hidden.canvas?.setAgent(.opencode)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        hidden.close()

        CanvasSession(id: id).setAgent(.claude)
        let before = try Data(contentsOf: file)
        let another = Search.Tab(shy: true)
        defer { another.close() }
        XCTAssertTrue(another.openCanvas(id: id))
        let canvas = try XCTUnwrap(another.canvas)
        XCTAssertEqual(canvas.agent, .codex)
        canvas.setAgent(.opencode)
        XCTAssertEqual(canvas.agent, .opencode)
        XCTAssertEqual(try Data(contentsOf: file), before)
    }

    func testLegacyClosedTerminalSurvivesSavingCanvasGhost() throws {
        let record = WindowRecord()
        let file = Store.file("recently-closed-terminals-\(browser.profileID.uuidString)-\(record.id.uuidString).json")
        let legacy: [[String: Any]] = [[
            "session": "legacy-terminal", "title": "Terminal", "name": "Shell",
            "index": 0, "at": 0, "front": false, "muted": false,
        ]]
        try JSONSerialization.data(withJSONObject: legacy).write(to: file)
        let previous = Browser(record: record)
        let canvas = try XCTUnwrap(previous.active)
        let id = UUID().uuidString.lowercased()
        XCTAssertTrue(canvas.openCanvas(id: id))
        previous.close(canvas)
        Disk.drain()
        previous.closeAll()

        let restored = Browser(record: record)
        defer { restored.closeAll() }
        XCTAssertEqual(restored.ghosts.map(\.url.absoluteString), ["x-terminal://legacy-terminal", "x-canvas://\(id)"])
        XCTAssertEqual(restored.ghosts.first?.name, "Shell")
    }
}
