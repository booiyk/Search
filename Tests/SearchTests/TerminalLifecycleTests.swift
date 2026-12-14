import AppKit
import XCTest
@testable import Search

@MainActor
final class TerminalLifecycleTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    private var names: [String] = []
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePrefs: (() -> Void)?

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        guard TerminalSession.tmuxPath != nil else { throw XCTSkip("tmux is required for lifecycle checks") }
        XCTAssertNotEqual(TerminalSession.tmuxServer, "agebrowser", "tests must use their own tmux server")
        let prefs = Shared.prefs
        let saved = (prefs.usesTabGroups, prefs.splitView, prefs.newTabEveryTime, prefs.privateTabsInSeparateWindow)
        restorePrefs = {
            prefs.usesTabGroups = saved.0
            prefs.splitView = saved.1
            prefs.newTabEveryTime = saved.2
            prefs.privateTabsInSeparateWindow = saved.3
        }
        prefs.usesTabGroups = false
        prefs.splitView = false
        prefs.newTabEveryTime = true
        prefs.privateTabsInSeparateWindow = false
    }

    override func tearDown() async throws {
        for browser in browsers {
            if Browsers.all.contains(where: { $0 === browser }) { Browsers.discard(browser) }
            else { browser.closeAll() }
        }
        Browsers.forgetClosed(spaces: Set(browsers.map(\.spaceID)), since: nil)
        windows.forEach { $0.close() }
        for name in names {
            _ = tmux(["kill-session", "-t", "=" + name])
        }
        restorePrefs?()
        names = []
        browsers = []
        windows = []
        try await super.tearDown()
    }

    func testClosedTerminalKeepsShellForReopenThenDiesWhenHistoryIsForgotten() async throws {
        let browser = makeBrowser()
        let tab = try await terminal(in: browser.newTab())
        let session = try XCTUnwrap(tab.terminal)
        XCTAssertEqual(tmux(["set-option", "-t", session.name, "@lifecycle", "same-shell"]), 0)
        browser.close(tab)
        XCTAssertTrue(exists(session.name), "Recently Closed owns the detached shell")
        browser.reopen()
        XCTAssertEqual(browser.active?.terminal?.name, session.name)
        XCTAssertEqual(tmux(["show-options", "-t", session.name, "@lifecycle"]), 0)
        browser.close(try XCTUnwrap(browser.active))
        browser.forgetClosed(since: nil)
        let stopped = await eventually { !self.exists(session.name) }
        XCTAssertTrue(stopped, "forgotten shells must be stopped")
    }

    func testHistoryLimitStopsOnlyTheEvictedTerminal() async throws {
        let browser = makeBrowser()
        let first = try await terminal(in: browser.newTab())
        let firstName = try XCTUnwrap(first.terminal?.name)
        browser.close(first)
        let kept = try await terminal(in: browser.newTab())
        let keptName = try XCTUnwrap(kept.terminal?.name)
        browser.close(kept)
        for number in 0..<11 {
            let tab = browser.newTab()
            tab.restore(url: URL(string: "https://terminal-limit.invalid/\(number)")!, title: "Page")
            browser.close(tab)
        }
        XCTAssertEqual(browser.recentlyClosed.count, 12)
        let stopped = await eventually { !self.exists(firstName) }
        XCTAssertTrue(stopped, "evicted sessions must not accumulate")
        XCTAssertTrue(exists(keptName), "the terminal still in Recently Closed must survive")
    }

    func testPrivateTerminalStopsWhenClosed() async throws {
        let browser = makeBrowser()
        let tab = try await terminal(in: browser.newShyTab())
        let name = try XCTUnwrap(tab.terminal?.name)
        browser.close(tab)
        XCTAssertTrue(browser.ghosts.isEmpty)
        let stopped = await eventually { !self.exists(name) }
        XCTAssertTrue(stopped)
    }

    func testForgettingOneGhostDoesNotKillAnotherLiveClient() async throws {
        let browser = makeBrowser()
        let closed = try await terminal(in: browser.newTab())
        let name = try XCTUnwrap(closed.terminal?.name)
        let other = makeBrowser()
        _ = try await terminal(in: other.newTab(), name: name)
        browser.close(closed)
        browser.forgetClosed(since: nil)
        XCTAssertTrue(exists(name), "another tab still owns this shell")
        let otherTab = try XCTUnwrap(other.tabs.first { $0.terminal?.name == name })
        other.close(otherTab)
        other.forgetClosed(since: nil)
        let stopped = await eventually { !self.exists(name) }
        XCTAssertTrue(stopped)
    }

    func testRetiringBrowserKeepsItsTerminalForSessionRestore() async throws {
        let browser = makeBrowser()
        let tab = try await terminal(in: browser.newTab())
        let name = try XCTUnwrap(tab.terminal?.name)
        let shape = browser.session(browser.tabs, active: tab.id)
        browser.closeAll()
        XCTAssertTrue(exists(name), "closing a window must preserve its saved session")
        var record = WindowRecord()
        record.rows[browser.spaceID.uuidString] = shape
        let restored = Browser(record: record)
        browsers.append(restored)
        XCTAssertEqual(restored.active?.terminal?.name, name)
        XCTAssertTrue(exists(name))
    }

    func testForgettingGhostKeepsTerminalSavedInAnInactiveSpace() async throws {
        let browser = makeBrowser()
        let tab = try await terminal(in: browser.newTab())
        let name = try XCTUnwrap(tab.terminal?.name)
        let elsewhere = UUID()
        browser.spaces.append(Space(id: elsewhere, name: "Other", colour: 0))
        let saved = browser.session([tab], active: tab.id)
        browser.record.rows[elsewhere.uuidString] = saved
        browser.close(tab)
        browser.forgetClosed(since: nil)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(exists(name), "a saved space still needs this shell")
    }

    func testForgottenClosedWindowStopsItsTerminal() async throws {
        let survivor = makeBrowser()
        _ = host(survivor)
        let browser = makeBrowser()
        let tab = try await terminal(in: browser.newTab())
        let name = try XCTUnwrap(tab.terminal?.name)
        let window = host(browser)
        Browsers.closing(window)
        XCTAssertTrue(Browsers.closedTerminalSessions.contains(name))
        XCTAssertTrue(exists(name), "the closed window can still be reopened")
        Browsers.forgetClosed(spaces: [browser.spaceID], since: nil)
        let stopped = await eventually { !self.exists(name) }
        XCTAssertTrue(stopped)
    }

    func testClearingHistoryDiscardsTerminalsAlreadyClosedInAClosedWindow() async throws {
        let survivor = makeBrowser()
        _ = host(survivor)
        let owner = makeBrowser()
        let window = host(owner)
        let tab = try await terminal(in: owner.newTab())
        let name = try XCTUnwrap(tab.terminal?.name)
        owner.newTab()
        owner.close(tab)
        let file = owner.terminalGhostsFile
        Disk.drain()
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        Browsers.closing(window)
        XCTAssertTrue(Browsers.closedTerminalSessions.contains(name))
        XCTAssertTrue(exists(name))
        survivor.clearHistory()
        Disk.drain()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let stopped = await eventually { !self.exists(name) }
        XCTAssertTrue(stopped)
    }

    func testDeletingUnloadedSpaceReleasesOnlyItsUnreferencedTerminal() async throws {
        let browser = makeBrowser()
        let space = Space(id: UUID(), name: "Test", colour: 0, sharesSignIns: true)
        browser.spaces.append(space)
        Spaces.write(browser.spaces, profile: browser.profileID)
        browser.enter(space.id)
        let tab = try await terminal(in: browser.newTab())
        let name = try XCTUnwrap(tab.terminal?.name)
        let shared = try await terminal(in: browser.newTab())
        let kept = try XCTUnwrap(shared.terminal?.name)
        browser.flushSession()
        browser.leaveSpaces()
        XCTAssertNil(browser.parked[space.id])
        XCTAssertTrue(browser.recoverableTerminalSessions.contains(name))
        let other = try await terminal(in: browser.newTab(), name: kept)
        browser.close(other)
        browser.deleteSpace(space.id)
        XCTAssertNil(browser.record.rows[space.id.uuidString])
        XCTAssertFalse(browser.recoverableTerminalSessions.contains(name))
        let stopped = await eventually { !self.exists(name) }
        XCTAssertTrue(stopped)
        XCTAssertTrue(exists(kept), "the other tab is still in Recently Closed")
    }

    func testDeletingUnloadedSpaceReleasesTerminalSavedOnDisk() async throws {
        let profile = Profiles.shared.add(named: "Terminal files")
        defer { Profiles.shared.delete(profile.id) }
        let browser = Browser(record: WindowRecord(space: profile.home))
        browsers.append(browser)
        XCTAssertTrue(browser.usesFiles)
        let space = Space(id: UUID(), name: "Test", colour: 0, sharesSignIns: true)
        browser.spaces.append(space)
        Spaces.write(browser.spaces, profile: profile.id)
        browser.enter(space.id)
        let tab = try await terminal(in: browser.newTab())
        let name = try XCTUnwrap(tab.terminal?.name)
        browser.flushSession()
        let last = try await terminal(in: browser.newTab())
        let pending = try XCTUnwrap(last.terminal?.name)
        // Keep the final write from leaveSpaces queued behind a slow disk operation.
        Disk.write(Store.file("terminal-test-delay")) { Thread.sleep(forTimeInterval: 0.3); return nil }
        browser.leaveSpaces()
        XCTAssertNil(browser.parked[space.id])
        XCTAssertTrue(Session.read(space: space.id).terminalSessions.contains(name))
        browser.deleteSpace(space.id)
        Disk.drain()
        XCTAssertTrue(Session.read(space: space.id).terminalSessions.isEmpty)
        let stopped = await eventually { !self.exists(name) && !self.exists(pending) }
        XCTAssertTrue(stopped)
    }

    func testQuitKeepsTerminalSavedForAProfileWithNoOpenWindow() async throws {
        _ = host(makeBrowser())
        let profile = Profiles.shared.add(named: "Terminal profile")
        defer { Profiles.shared.delete(profile.id) }
        let owner = Browser(record: WindowRecord(space: profile.home))
        browsers.append(owner)
        let window = host(owner)
        let tab = try await terminal(in: owner.newTab())
        let name = try XCTUnwrap(tab.terminal?.name)
        Browsers.closing(window)
        Browsers.flush()
        Disk.drain()
        XCTAssertTrue(Session.read(space: profile.home).terminalSessions.contains(name))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(exists(name))
    }

    func testQuitReleasesPrivateAndClosedWindowSessionsButKeepsRestorableOnes() async throws {
        let browser = makeBrowser()
        _ = host(browser)
        let open = try await terminal(in: browser.newTab())
        let saved = try XCTUnwrap(open.terminal?.name)
        let tab = try await terminal(in: browser.newTab())
        let ghost = try XCTUnwrap(tab.terminal?.name)
        browser.close(tab)
        let owner = makeBrowser()
        let window = host(owner)
        let other = try await terminal(in: owner.newTab())
        let closed = try XCTUnwrap(other.terminal?.name)
        Browsers.closing(window)
        let hidden = try await terminal(in: browser.newShyTab())
        let name = try XCTUnwrap(hidden.terminal?.name)
        Browsers.flush()
        Disk.drain()
        let stopped = await eventually { !self.exists(name) && !self.exists(closed) }
        XCTAssertTrue(stopped)
        XCTAssertTrue(exists(saved))
        XCTAssertTrue(exists(ghost))
    }

    func testClosedWindowLimitStopsEvictedTerminal() async throws {
        _ = host(makeBrowser())
        let browser = makeBrowser()
        let tab = try await terminal(in: browser.newTab())
        let name = try XCTUnwrap(tab.terminal?.name)
        Browsers.closing(host(browser))
        for _ in 0..<10 { Browsers.closing(host(makeBrowser())) }
        XCTAssertFalse(Browsers.closedTerminalSessions.contains(name))
        let stopped = await eventually { !self.exists(name) }
        XCTAssertTrue(stopped)
    }

    func testStoppedClientStillCleansUpItsServerSession() async throws {
        let browser = makeBrowser()
        let tab = try await terminal(in: browser.newTab())
        let session = try XCTUnwrap(tab.terminal)
        session.view.process.terminate()
        let detached = await eventually { !session.isRunning }
        XCTAssertTrue(detached)
        XCTAssertTrue(exists(session.name))
        session.terminate()
        let stopped = await eventually { !self.exists(session.name) }
        XCTAssertTrue(stopped)
    }

    func testKillSessionDoesNotMatchAnUnrelatedNamePrefix() async throws {
        let browser = makeBrowser()
        let tab = try await terminal(in: browser.newTab())
        let name = try XCTUnwrap(tab.terminal?.name)
        tab.terminal?.terminate(preservingSession: true)
        TerminalSession.killSession(String(name.dropLast()))
        // A synchronous query after the asynchronous kill request has settled.
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(exists(name))
    }

    private func host(_ browser: Browser) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 640, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        browser.window = window
        Browsers.register(browser)
        windows.append(window)
        return window
    }

    private func makeBrowser() -> Browser {
        let browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        browser.tabGroups = []
        browsers.append(browser)
        return browser
    }

    private func terminal(in tab: Search.Tab, name: String? = nil) async throws -> Search.Tab {
        let name = name ?? "lifecycle-" + UUID().uuidString.lowercased()
        names.append(name)
        XCTAssertTrue(tab.openTerminal(session: name, directory: NSTemporaryDirectory()))
        guard await eventually({ self.exists(name) }) else {
            XCTFail("test terminal did not start")
            throw XCTUnwrapError()
        }
        return tab
    }

    private func exists(_ name: String) -> Bool { tmux(["has-session", "-t", "=" + name]) == 0 }

    @discardableResult
    private func tmux(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: TerminalSession.tmuxPath!)
        process.arguments = ["-L", TerminalSession.tmuxServer] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { XCTFail("tmux failed to launch: \(error)"); return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }

    private func eventually(_ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return condition()
    }

    private struct XCTUnwrapError: Error {}
}
