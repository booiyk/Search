import AppKit
import SwiftTerm
import SwiftUI
import WebKit
import XCTest
@testable import Search

@MainActor
final class DeveloperWorkflowTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }
    private var browser: Browser!
    private var sessions: [TerminalSession] = []
    private var restorePrefs: (() -> Void)?
    private var restoreShell: (() -> Void)?

    /// A window that says it is key, so its front tab counts as being looked at.
    private final class KeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let saved = (prefs.usesTabGroups, prefs.newTabEveryTime, prefs.privateTabsInSeparateWindow)
        restorePrefs = {
            prefs.usesTabGroups = saved.0
            prefs.newTabEveryTime = saved.1
            prefs.privateTabsInSeparateWindow = saved.2
        }
        prefs.usesTabGroups = false
        prefs.newTabEveryTime = true
        prefs.privateTabsInSeparateWindow = false
        browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        browser.newTab()
    }

    override func tearDown() async throws {
        restoreShell?()
        browser.closeAll(preservingTerminals: false)
        for session in sessions { session.terminate(); TerminalSession.killSession(session.name) }
        restorePrefs?()
        browser = nil
        sessions = []
    }

    func testCanvasReturnsToTheSameAgentAndPersistsTheAssociation() async throws {
        let canvas = try canvas()
        let node = try XCTUnwrap(canvas.folders.first)
        let first = await canvas.launch(node, agent: .codex, in: browser)
        let session = try XCTUnwrap(first?.terminal)
        sessions.append(session)
        browser.newTab()
        let count = browser.tabs.count
        let second = await canvas.launch(node, agent: .codex, in: browser)
        XCTAssertTrue(first === second)
        XCTAssertEqual(browser.tabs.count, count)
        XCTAssertEqual(browser.activeID, first?.id)
        let restored = CanvasSession(id: canvas.id)
        XCTAssertEqual(restored.terminalNames(for: node)[CanvasAgent.codex.rawValue], session.name)
        let again = await restored.launch(node, agent: .codex, in: browser)
        XCTAssertTrue(again === first)
    }

    func testCanvasTerminalsStandUnderTheCanvasTab() async throws {
        let fixture = try canvas()
        let canvasTab = browser.newTab()
        canvasTab.openCanvas(id: fixture.id)
        let session = try XCTUnwrap(canvasTab.canvas)
        let node = try XCTUnwrap(session.folders.first)
        let between = browser.newTab()
        let launched = await session.launch(node, agent: .codex, in: browser)
        let term = try XCTUnwrap(launched)
        sessions.append(try XCTUnwrap(term.terminal))
        // Under its canvas in the row, past the tab that stood between them.
        XCTAssertEqual(browser.canvasHead(of: term), canvasTab.id)
        let tabs = browser.tabs
        XCTAssertEqual(tabs.firstIndex(where: { $0.id == term.id }),
                       tabs.firstIndex(where: { $0.id == canvasTab.id }).map { $0 + 1 })
        let loose = browser.looseRow
        XCTAssertEqual(loose.firstIndex(where: { $0.id == term.id }),
                       loose.firstIndex(where: { $0.id == canvasTab.id }).map { $0 + 1 })
        XCTAssertTrue(loose.contains(where: { $0.id == between.id }))
        // With the canvas tab gone, the terminal is an ordinary tab again.
        browser.close(canvasTab)
        XCTAssertNil(browser.canvasHead(of: term))
    }

    func testAFurtherAgentGetsATerminalOfItsOwnUnderTheCanvas() async throws {
        let fixture = try canvas()
        let canvasTab = browser.newTab()
        canvasTab.openCanvas(id: fixture.id)
        let session = try XCTUnwrap(canvasTab.canvas)
        let node = try XCTUnwrap(session.folders.first)
        let one = await session.launch(node, agent: .codex, in: browser)
        let first = try XCTUnwrap(one)
        sessions.append(try XCTUnwrap(first.terminal))
        let two = await session.launch(node, agent: .codex, another: true, in: browser)
        let second = try XCTUnwrap(two)
        sessions.append(try XCTUnwrap(second.terminal))
        XCTAssertFalse(first === second)
        XCTAssertEqual(CanvasAgent.slots(in: session.terminalNames(for: node)).map(\.name),
                       [first.terminal?.name, second.terminal?.name])
        XCTAssertEqual(browser.canvasTerminals()[canvasTab.id]?.map(\.id), [first.id, second.id])
        // Without asking for another, the first one is found again.
        let again = await session.launch(node, agent: .codex, in: browser)
        XCTAssertTrue(again === first)
    }

    func testTheCablesChooseWhichFoldersRunTogether() async throws {
        let fixture = try canvas()
        let canvasTab = browser.newTab()
        canvasTab.openCanvas(id: fixture.id)
        let session = try XCTUnwrap(canvasTab.canvas)
        let joined = try XCTUnwrap(session.folders.first)
        let loose = TestWorld.home.appendingPathComponent("loose-\(fixture.id)")
        try FileManager.default.createDirectory(at: loose, withIntermediateDirectories: true)
        session.add([loose])
        let other = try XCTUnwrap(session.folders.last)
        session.toggleConnection(other.id)
        let opened = await session.launchConnected(in: browser)
        sessions += opened.compactMap(\.terminal)
        XCTAssertEqual(opened.count, 1)
        XCTAssertEqual(session.terminalNames(for: joined).count, 1)
        XCTAssertTrue(session.terminalNames(for: other).isEmpty, "no cable, not run")
        XCTAssertEqual(browser.activeID, canvasTab.id, "the canvas stays in front")
        session.toggleConnection(other.id)
        let both = await session.launchConnected(in: browser)
        sessions += both.compactMap(\.terminal)
        XCTAssertEqual(both.count, 2)
        XCTAssertTrue(both.contains { $0 === opened.first }, "one already at work is found, not doubled")
    }

    func testCanvasTerminalDraggedOutStaysOutAndBackIn() async throws {
        let fixture = try canvas()
        let canvasTab = browser.newTab()
        canvasTab.openCanvas(id: fixture.id)
        let session = try XCTUnwrap(canvasTab.canvas)
        let node = try XCTUnwrap(session.folders.first)
        _ = browser.newTab()
        let launched = await session.launch(node, agent: .codex, in: browser)
        let term = try XCTUnwrap(launched)
        sessions.append(try XCTUnwrap(term.terminal))
        XCTAssertEqual(browser.canvasHead(of: term), canvasTab.id)
        // Dragged out: out it stays, even moved to the row's end.
        browser.setCanvasTerminalDetached(term, detached: true)
        XCTAssertNil(browser.canvasHead(of: term))
        XCTAssertEqual(browser.canvasHead(of: term, includingDetached: true), canvasTab.id)
        let name = try XCTUnwrap(term.terminal?.name)
        XCTAssertTrue(CanvasSession(id: fixture.id).folders.first?.detached?.contains(name) == true)
        browser.moveDisplayedTab(term, to: browser.displayedTabs.count - 1)
        XCTAssertTrue(browser.tabs.last === term)
        XCTAssertNil(browser.canvasHead(of: term))
        // Back under its canvas, and the row settles it there again.
        browser.setCanvasTerminalDetached(term, detached: false)
        XCTAssertEqual(browser.canvasHead(of: term), canvasTab.id)
        let tabs = browser.tabs
        XCTAssertEqual(tabs.firstIndex(where: { $0.id == term.id }),
                       tabs.firstIndex(where: { $0.id == canvasTab.id }).map { $0 + 1 })
    }

    func testRunCodexHereLeavesOtherFolderRunningAndStartsInSelectedFolder() async throws {
        guard TerminalSession.tmuxPath != nil else { throw XCTSkip("tmux required") }
        let other = browser.startAgent(in: TestWorld.home.path, command: "sleep 30", label: "Other")
        let old = try XCTUnwrap(other.terminal)
        sessions.append(old)
        let ready = await eventually { await TerminalSession.agentStatus(old.name)?.running == true }
        XCTAssertTrue(ready)
        let canvas = try canvas(linkedTo: old.name)
        let node = try XCTUnwrap(canvas.folders.first)
        canvas.setAgent(.claude)
        let tab = await canvas.launch(node, agent: .codex, in: browser)
        let fresh = try XCTUnwrap(tab?.terminal)
        sessions.append(fresh)
        XCTAssertFalse(tab === other)
        XCTAssertTrue(browser.active === tab)
        XCTAssertTrue(old.isRunning)
        XCTAssertEqual(canvas.agent, .claude)
        XCTAssertEqual(canvas.terminalNames(for: node)["codex"], fresh.name)
        let project = URL(fileURLWithPath: node.path)
        let started = project.appendingPathComponent("started")
        let ran = await eventually { FileManager.default.fileExists(atPath: started.path) }
        XCTAssertTrue(ran)
        let args = try String(contentsOf: started, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(args, [node.path, "--cd", node.path])
        try Data().write(to: project.appendingPathComponent("finish"))
        let finished = await eventually { await TerminalSession.agentStatus(fresh.name)?.running == false }
        XCTAssertTrue(finished)
        XCTAssertTrue(fresh.isRunning)
        let next = await canvas.launch(node, agent: .codex, in: browser)
        sessions.append(try XCTUnwrap(next?.terminal))
        XCTAssertFalse(next === tab, "Run must not just focus a shell after the CLI exits")
    }

    func testRunHereDoesNotUseRestoredShellWithoutAgent() async throws {
        let shell = browser.newTerminalTab()
        let old = try XCTUnwrap(shell.terminal)
        sessions.append(old)
        let canvas = try canvas(linkedTo: old.name)
        let node = try XCTUnwrap(canvas.folders.first)
        let next = await canvas.launch(node, agent: .codex, in: browser)
        sessions.append(try XCTUnwrap(next?.terminal))
        XCTAssertFalse(next === shell)
        XCTAssertTrue(old.isRunning)
        let started = await eventually { FileManager.default.fileExists(atPath: node.path + "/started") }
        XCTAssertTrue(started)
    }

    func testMissingCanvasFolderDoesNotStartAgentInHome() async throws {
        let canvas = try canvas(path: TestWorld.home.appendingPathComponent(UUID().uuidString).path)
        let count = browser.tabs.count
        let node = try XCTUnwrap(canvas.folders.first)
        let tab = await canvas.launch(node, agent: .codex, in: browser)
        XCTAssertNil(tab)
        XCTAssertEqual(browser.tabs.count, count)
        XCTAssertTrue(browser.announcement?.contains(node.name) == true)
        XCTAssertTrue(canvas.terminalNames(for: node).isEmpty)
    }

    func testPrivateCanvasDoesNotSaveItsTerminalAssociation() async throws {
        let canvas = try canvas()
        let node = try XCTUnwrap(canvas.folders.first)
        let tab = await canvas.launch(node, agent: .claude, in: browser, privateTab: true)
        sessions.append(try XCTUnwrap(tab?.terminal))
        XCTAssertTrue(try XCTUnwrap(tab).shy)
        let again = await canvas.launch(node, agent: .claude, in: browser, privateTab: true)
        XCTAssertTrue(again === tab)
        XCTAssertTrue(CanvasSession(id: canvas.id).terminalNames(for: node, privateTab: true).isEmpty)
        XCTAssertTrue(CanvasSession(id: canvas.id).terminalNames(for: node).isEmpty)
    }

    func testCanvasReopensItsClosedAgentSession() async throws {
        guard TerminalSession.tmuxPath != nil else { throw XCTSkip("tmux required") }
        let canvas = try canvas()
        let ownNode = try XCTUnwrap(canvas.folders.first)
        let first = await canvas.launch(ownNode, agent: .codex, in: browser)
        let session = try XCTUnwrap(first?.terminal)
        sessions.append(session)
        let active = await eventually { await TerminalSession.agentStatus(session.name)?.running == true }
        XCTAssertTrue(active)
        browser.newTab()
        browser.close(try XCTUnwrap(first))
        XCTAssertTrue(browser.ghosts.contains { $0.url.host == session.name })
        let restored = await canvas.launch(ownNode, agent: .codex, in: browser)
        sessions.append(try XCTUnwrap(restored?.terminal))
        XCTAssertEqual(restored?.terminal?.name, session.name)
        XCTAssertFalse(browser.ghosts.contains { $0.url.host == session.name })
    }

    func testAddressFieldOpensWebPagesInNewTabsFromCanvasAndTerminal() async throws {
        let destination = LocalPageServer.Page(type: "text/html", body: "<title>Destination</title>")
        let server = try LocalPageServer(["/canvas": destination, "/terminal": destination])
        defer { server.stop() }
        for path in ["/canvas", "/terminal"] {
            let url = server.url(path)
            let source = browser.newTab()
            let original: String
            if path == "/terminal" {
                XCTAssertTrue(source.openTerminal())
                let session = try XCTUnwrap(source.terminal)
                sessions.append(session)
                original = "x-terminal://\(session.name)"
            } else {
                let id = UUID().uuidString.lowercased()
                XCTAssertTrue(source.openCanvas(id: id))
                original = "x-canvas://\(id)"
            }
            browser.editing = false
            browser.edit()
            browser.typed = url.absoluteString
            browser.submit()
            let page = try XCTUnwrap(browser.active)
            XCTAssertFalse(page === source)
            XCTAssertEqual(page.address, url)
            XCTAssertNil(source.address)
            XCTAssertNil(source.built)
            let saved = browser.session(browser.tabs, active: page.id)
            XCTAssertTrue(saved.tabs.contains { $0.url == original })
            XCTAssertEqual(saved.tabs.firstIndex { $0.url == url.absoluteString }, saved.active)
            let received = await eventually { server.requests.contains(path) }
            XCTAssertTrue(received)
        }
    }

    func testClickingAddressSuggestionOnPrivateCanvasStaysPrivate() throws {
        let source = browser.newShyTab()
        XCTAssertTrue(source.openCanvas())
        let url = try XCTUnwrap(URL(string: "about:blank#private"))
        browser.take(Suggestion(key: "private", title: "Private", url: url, kind: .bookmark))
        let page = try XCTUnwrap(browser.active)
        XCTAssertFalse(page === source)
        XCTAssertTrue(page.shy)
        XCTAssertTrue(page.store === source.store)
        XCTAssertNil(source.address)
        XCTAssertEqual(page.address, url)
        browser.submit(address: url)
        XCTAssertTrue(browser.active === page)
    }

    func testCommandClickBareLocalURLUsesTerminalCoordinates() throws {
        let view = SearchTerminalView(frame: CGRect(x: 0, y: 0, width: 820, height: 520))
        let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.contentView = nil; window.close() }
        view.feed(text: "ready localhost:3000/docs")
        var opened: [URL] = []
        view.openWeb = { opened.append($0) }
        let dims = view.terminalDimensions, size = view.getOptimalFrameSize().size
        let point = view.convert(CGPoint(x: 10.5 * size.width / CGFloat(dims.cols),
                                        y: view.bounds.height - 0.5 * size.height / CGFloat(dims.rows)), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: .command,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { view.mouseDown(with: event) } else { view.mouseUp(with: event) }
        }
        XCTAssertEqual(opened.map(\.absoluteString), ["http://localhost:3000/docs"])
    }

    func testAgentCompletionDiffersFromTheTmuxClientsLifetimeAndSurvivesReconnect() async throws {
        guard TerminalSession.tmuxPath != nil else { throw XCTSkip("tmux required") }
        let gate = TestWorld.home.appendingPathComponent(UUID().uuidString).path
        let session = TerminalSession(directory: NSTemporaryDirectory(), command: "while [ ! -f '\(gate)' ]; do sleep 0.05; done")
        sessions.append(session)
        XCTAssertEqual(session.agentRunning, true)
        try await Task.sleep(for: .milliseconds(300))
        await session.refreshAgentStatus()
        XCTAssertEqual(session.agentRunning, true)
        FileManager.default.createFile(atPath: gate, contents: Data())
        let finished = await eventually {
            await session.refreshAgentStatus()
            return session.agentRunning == false
        }
        XCTAssertTrue(finished)
        XCTAssertTrue(session.isRunning, "the shell remains available after the agent ends")
        session.terminate(preservingSession: true)
        let restored = TerminalSession(name: session.name)
        sessions.append(restored)
        let known = await eventually {
            await restored.refreshAgentStatus()
            return restored.agentRunning == false
        }
        XCTAssertTrue(known)
    }

    func testEachTurnNotifiesTheBackgroundTerminalWithoutSwitchingTabs() async throws {
        let project = try XCTUnwrap(try canvas().folders.first)
        let command = #"""
        printf '\033]7501;state=working:app=codex\033\\'
        printf '\033]7501;state=done:app=codex:msg=cHJpdmF0ZQ==\033\\'
        printf '\033]7501;state=done:app=codex\007'
        printf '\033]7501;state=working:app=codex\007\033]7501;state=done:app=codex\007'
        [[ -r "$CLAUDE_CODE_PLUGIN_DIRS/hooks/hooks.json" ]] && printf '\033]777;search-claude-stop\007'
        : > "$ZDOTDIR/emitted"
        """#
        let tab = browser.startAgent(in: project.path, command: command, label: "Private project name")
        let session = try XCTUnwrap(tab.terminal)
        sessions.append(session)
        let other = browser.newTab()
        // Keep the main thread busy until the agent has emitted all its turns.
        let emitted = project.path + "/emitted"
        for _ in 0..<200 {
            if FileManager.default.fileExists(atPath: emitted) { break }
            usleep(10_000)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: emitted))
        let exited = await eventually { session.agentRunning == false }
        XCTAssertTrue(exited)
        XCTAssertTrue(session.isRunning)
        XCTAssertTrue(browser.active === other)
        let notes = SiteNotifications.shared.recorded.filter { $0["tab"] == tab.id.uuidString }
        let place = (project.path as NSString).lastPathComponent
        XCTAssertEqual(notes, ["Codex", "Codex", "Claude Code"].map {
            ["kind": "terminal", "tab": tab.id.uuidString, "title": "\($0) — \(place)", "body": AppLocalization.text("Task finished.")]
        })
        // Behind another tab, its icon says so until the tab is picked.
        XCTAssertEqual(tab.agentSign, .done)
        XCTAssertFalse(tab.agentWaitsUnseen, "only a question blinks")
        browser.agentsSeen()
        XCTAssertEqual(tab.agentSign, .done, "the window in front shows another tab")
        browser.select(tab)
        XCTAssertNil(tab.agentSign)
        // tmux may select the most recently attached client for send-keys.
        if let tmux = TerminalSession.tmuxPath {
            let input = try Process.run(URL(fileURLWithPath: tmux), arguments: [
                "-L", TerminalSession.tmuxServer, "send-keys", "-t", "=" + session.name + ":", "C-u",
            ])
            input.waitUntilExit()
            XCTAssertEqual(input.terminationStatus, 0, "Observing turns must not block terminal input")
        }
        let info = ["search.kind": "terminal", SiteNotifications.senderKey: tab.id.uuidString]
        XCTAssertTrue(SiteNotifications.tabToBringForward(info, from: nil, among: [browser])?.1 === tab)
        browser.close(tab)
        XCTAssertNil(SiteNotifications.tabToBringForward(info, from: nil, among: [browser]))
    }

    func testSeenTerminalTabFinishesQuietly() async throws {
        let project = try XCTUnwrap(try canvas().folders.first)
        let command = #"""
        while [[ ! -f "$ZDOTDIR/go" ]]; do sleep 0.05; done
        printf '\033]7501;state=working:app=codex\007\033]7501;state=done:app=codex\007'
        : > "$ZDOTDIR/emitted"
        """#
        let tab = browser.startAgent(in: project.path, command: command, label: "Watched")
        let session = try XCTUnwrap(tab.terminal)
        sessions.append(session)
        // The tab is the front tab of a key window: its finish is seen, not told.
        let window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                               styleMask: [], backing: .buffered, defer: true)
        browser.window = window
        XCTAssertTrue(browser.active === tab)
        try Data().write(to: URL(fileURLWithPath: project.path + "/go"))
        let emitted = await eventually { FileManager.default.fileExists(atPath: project.path + "/emitted") }
        XCTAssertTrue(emitted)
        let exited = await eventually { session.agentRunning == false }
        XCTAssertTrue(exited)
        XCTAssertTrue(SiteNotifications.shared.recorded.filter { $0["tab"] == tab.id.uuidString }.isEmpty)
        XCTAssertNil(tab.agentNews)
    }

    func testFailedAgentLaunchNotifiesOnceAndLeavesTheShellRunning() async throws {
        let project = try XCTUnwrap(try canvas().folders.first)
        let tab = browser.startAgent(in: project.path, command: CanvasAgent.opencode.command, label: "Private project")
        let session = try XCTUnwrap(tab.terminal)
        sessions.append(session)
        let exited = await eventually { session.agentRunning == false }
        XCTAssertTrue(exited)
        XCTAssertTrue(session.isRunning)
        let notes = SiteNotifications.shared.recorded.filter { $0["tab"] == tab.id.uuidString }
        let place = (project.path as NSString).lastPathComponent
        XCTAssertEqual(notes, [["kind": "terminal", "tab": tab.id.uuidString, "title": "OpenCode — \(place)",
                                "body": AppLocalization.text("Something went wrong. Check the Terminal.")]])
    }

    func testInterruptingTheAgentEndsItsSessionWithoutReportingAnError() async throws {
        let project = try XCTUnwrap(try canvas().folders.first)
        let tab = browser.startAgent(in: project.path, command: "echo ready; /bin/sleep 30", label: "Agent")
        let session = try XCTUnwrap(tab.terminal)
        sessions.append(session)
        let ready = await eventually { session.view.visibleRowsText(0..<3).joined().contains("ready") }
        XCTAssertTrue(ready)
        session.view.send(txt: "\u{3}")
        let exited = await eventually { session.agentRunning == false }
        XCTAssertTrue(exited)
        XCTAssertTrue(session.isRunning)
        let notes = SiteNotifications.shared.recorded.filter { $0["tab"] == tab.id.uuidString }
        XCTAssertEqual(notes.compactMap { $0["body"] }, [AppLocalization.text("The agent session ended.")])
    }

    func testPrivateAgentOnlyAnnouncesInsideItsWindow() async throws {
        let spaces = browser.prefs.usesSpaces
        browser.prefs.usesSpaces = true
        defer { browser.prefs.usesSpaces = spaces }
        let source = browser.spaceID
        let project = try XCTUnwrap(try canvas().folders.first)
        let tab = browser.startAgent(in: project.path, command: #"echo ready; read -r line && printf '\033]777;search-claude-error\007'"#,
                                     label: "Private project", shy: true)
        let session = try XCTUnwrap(tab.terminal)
        sessions.append(session)
        let ready = await eventually { session.view.visibleRowsText(0..<3).joined().contains("ready") }
        XCTAssertTrue(ready)
        let other = Space(id: UUID(), name: "Other", colour: 1, sharesSignIns: true)
        browser.spaces.append(other)
        browser.switchSpace(to: other.id)
        session.view.send(txt: "finish\r")
        let received = await eventually { self.browser.announcedTab == tab.id }
        XCTAssertTrue(received)
        XCTAssertEqual(browser.announcement,
                       "Claude Code — \((project.path as NSString).lastPathComponent) · \(AppLocalization.text("Something went wrong. Check the Terminal."))")
        XCTAssertEqual(browser.spaceID, other.id)
        XCTAssertFalse(SiteNotifications.shared.recorded.contains { $0["tab"] == tab.id.uuidString })
        let info = ["search.kind": "terminal", SiteNotifications.senderKey: tab.id.uuidString]
        XCTAssertNil(SiteNotifications.tabToBringForward(info, from: nil, among: [browser]))
        browser.goToAnnouncedTab()
        XCTAssertEqual(browser.spaceID, source)
        XCTAssertTrue(browser.active === tab)
    }

    func testSharedTmuxKeepsTheTurnWhenItsOriginalTabCloses() async throws {
        guard TerminalSession.tmuxPath != nil else { throw XCTSkip("tmux required") }
        let project = try XCTUnwrap(try canvas().folders.first)
        let command = #"""
        echo ready
        read -r line
        printf '\033]7501;state=working:app=opencode\007\033]777;search-claude-stop\007'
        read -r line
        printf '\033]7501;state=idle:app=opencode\007'
        """#
        let first = browser.startAgent(in: project.path, command: command, label: "Shared")
        let original = try XCTUnwrap(first.terminal)
        sessions.append(original)
        let ready = await eventually { original.view.visibleRowsText(0..<3).joined().contains("ready") }
        XCTAssertTrue(ready)
        let second = browser.newTab()
        XCTAssertTrue(second.openTerminal(session: original.name))
        let peer = try XCTUnwrap(second.terminal)
        sessions.append(peer)
        let attached = await eventually { peer.view.visibleRowsText(0..<3).joined().contains("ready") }
        XCTAssertTrue(attached)
        let start = SiteNotifications.shared.recorded.count
        peer.view.send(txt: "start\r")
        let firstNotice = await eventually { SiteNotifications.shared.recorded.count > start }
        XCTAssertTrue(firstNotice)
        browser.close(first)
        peer.view.send(txt: "finish\r")
        let exited = await eventually { peer.agentRunning == false }
        XCTAssertTrue(exited)
        let notices = SiteNotifications.shared.recorded.dropFirst(start)
        XCTAssertEqual(notices.compactMap { $0["title"] },
                       ["Claude Code", "OpenCode"].map { "\($0) — \((project.path as NSString).lastPathComponent)" })
        XCTAssertEqual(notices.compactMap { $0["tab"] }, [first.id.uuidString, second.id.uuidString])
    }

    func testTerminalLinksOpenInSearchAndKeepTheSourcePrivacy() throws {
        let tab = browser.newShyTab()
        XCTAssertTrue(tab.openTerminal())
        let session = try XCTUnwrap(tab.terminal)
        sessions.append(session)
        let view = try XCTUnwrap(session.view as? SearchTerminalView)
        for link in ["http://localhost:3000/docs", "https://example.invalid/help"] {
            view.requestOpenLink(source: view, request: TerminalLinkRequest(link: link, params: [:], isExplicit: false))
            XCTAssertEqual(browser.active?.address?.absoluteString, link)
            XCTAssertTrue(try XCTUnwrap(browser.active).shy)
            XCTAssertNotEqual(browser.activeID, tab.id)
        }
        XCTAssertEqual(SearchTerminalView.webURL("0.0.0.0:8080/")?.absoluteString, "http://localhost:8080/")
        XCTAssertNil(SearchTerminalView.webURL("javascript:alert(1)", explicit: true))
        XCTAssertNil(SearchTerminalView.webURL("file:///tmp/a", explicit: true))
        XCTAssertNil(SearchTerminalView.webURL("localhost:3000", explicit: true), "OSC 8 targets must have a scheme")
        XCTAssertNil(SearchTerminalView.webURL("https://example.invalid/\nother"))
    }

    func testBareLocalLinksAreDetectedAtTheClickedWordOnly() {
        let text = "ready localhost:3000/docs and [::1]:8080/health"
        XCTAssertEqual(SearchTerminalView.localURL(in: text, utf16Offset: 12)?.absoluteString, "http://localhost:3000/docs")
        XCTAssertEqual(SearchTerminalView.localURL(in: text, utf16Offset: 34)?.absoluteString, "http://[::1]:8080/health")
        XCTAssertNil(SearchTerminalView.localURL(in: text, utf16Offset: 2))
        XCTAssertNil(SearchTerminalView.localURL(in: "notlocalhost:3000", utf16Offset: 7))
        XCTAssertNil(SearchTerminalView.localURL(in: "localhost:999999", utf16Offset: 4))
        XCTAssertNil(SearchTerminalView.localURL(in: "localhost:99999", utf16Offset: 4))
    }

    func testWebPasteDoesNotSubmitOrInjectTerminalControls() {
        XCTAssertEqual(TerminalSession.webPaste("one\r\ntwo\nthree\r", bracketed: false), "one two three ")
        XCTAssertEqual(TerminalSession.webPaste("one\ntwo", bracketed: true), "one\ntwo")
        XCTAssertEqual(TerminalSession.webPaste("a\u{1b}[201~b\u{3}", bracketed: true), "a [201~b ")
    }

    func testSendingDoesNotJumpBackAfterTheUserSwitchesAway() async throws {
        let terminal = browser.newTerminalTab()
        sessions.append(try XCTUnwrap(terminal.terminal))
        let page = browser.newTab()
        page.go(to: URL(string: "about:blank#stale")!)
        browser.select(page)
        _ = page.web
        let other = browser.newTab()
        browser.select(page)
        browser.sendPageToTerminal()
        browser.select(other)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(browser.activeID, other.id)
    }

    func testShortcutSendsSelectionThenURLToTheLastCompatibleTerminal() async throws {
        let terminal = browser.newTerminalTab()
        let session = try XCTUnwrap(terminal.terminal)
        sessions.append(session)
        let privateTab = browser.newShyTab()
        XCTAssertTrue(privateTab.openTerminal())
        sessions.append(try XCTUnwrap(privateTab.terminal))
        browser.select(terminal)
        let page = browser.newTab()
        page.go(to: URL(string: "about:blank#workflow")!)
        browser.select(page)
        let web = page.web
        try await Task.sleep(for: .milliseconds(300))
        try await web.evaluateJavaScript("document.body.innerHTML = '<p id=words>fix this bug</p>'; let r = document.createRange(); r.selectNodeContents(document.getElementById('words')); getSelection().removeAllRanges(); getSelection().addRange(r)")
        XCTAssertTrue(browser.terminalForWeb === terminal, "source \(String(describing: browser.tabInFront?.address)) web \(String(describing: browser.tabInFront?.isWeb)) target \(String(describing: browser.terminalForWeb?.id)), expected \(terminal.id)")
        let board = NSPasteboard.general.changeCount
        browser.sendPageToTerminal()
        let focused = await eventually { self.browser.activeID == terminal.id }
        XCTAssertTrue(focused)
        XCTAssertEqual(NSPasteboard.general.changeCount, board)
        let pastedSelection = await eventually { session.view.visibleRowsText(0..<session.view.terminalDimensions.rows).joined().contains("fix this bug") }
        XCTAssertTrue(pastedSelection)
        session.view.send(txt: "\u{15}")
        browser.select(page)
        try await web.evaluateJavaScript("getSelection().removeAllRanges()")
        browser.sendPageToTerminal()
        let focusedAgain = await eventually { self.browser.activeID == terminal.id }
        XCTAssertTrue(focusedAgain)
        let pastedURL = await eventually { session.view.visibleRowsText(0..<session.view.terminalDimensions.rows).joined().contains("about:blank#workflow") }
        XCTAssertTrue(pastedURL)
        XCTAssertEqual(Command.named("view.sendToTerminal")?.defaultKey, KeyCombo("return", shift: true))
        XCTAssertEqual(Command.all.filter { $0.defaultKey == KeyCombo("return", shift: true) }.count, 1)
        // The key monitor's, not a menu item's, which would take ⌘↩ from the page too.
        XCTAssertEqual(ShortcutStore.shared.customCommand(on: KeyCombo("return", shift: true))?.id, "view.sendToTerminal")
        XCTAssertNil(ShortcutStore.shared.customCommand(on: KeyCombo("return")))
    }

    func testTheCanvasKnowsAnAgentThatWaitsAndGivesItNoTask() async throws {
        let project = try XCTUnwrap(try canvas().folders.first)
        let command = #"""
        printf '\033]7501;state=blocked:kind=permission:app=codex\007'
        read -r line
        printf '\033]7501;state=idle:app=codex\007'
        read -r line; print -r -- "$line" > "$ZDOTDIR/task"
        """#
        let tab = browser.startAgent(in: project.path, command: command, label: "Agent")
        let session = try XCTUnwrap(tab.terminal)
        sessions.append(session)
        browser.newTab()
        XCTAssertFalse(session.give(task: "too early"), "nothing heard from it yet")
        let waiting = await eventually { session.activity == .waiting }
        XCTAssertTrue(waiting)
        XCTAssertFalse(session.give(task: "yes"), "Return would answer its question")
        XCTAssertEqual(tab.agentSign, .waiting)
        XCTAssertTrue(tab.agentWaitsUnseen)
        browser.activeID = tab.id
        tab.agentNews = .waiting
        browser.agentsSeen()
        XCTAssertFalse(tab.agentWaitsUnseen)
        XCTAssertEqual(tab.agentSign, .waiting, "looked at, and still not answered")
        XCTAssertEqual(SiteNotifications.shared.recorded.last { $0["tab"] == tab.id.uuidString }?["body"],
                       AppLocalization.text("Waiting for your answer."))
        session.view.send(txt: "\r")
        let ready = await eventually { session.activity == .ready }
        XCTAssertTrue(ready)
        XCTAssertTrue(session.give(task: "tidy up"))
        let task = URL(fileURLWithPath: project.path + "/task")
        let given = await eventually { (try? String(contentsOf: task, encoding: .utf8)) == "tidy up\n" }
        XCTAssertTrue(given)
        let ended = await eventually { session.agentRunning == false }
        XCTAssertTrue(ended)
        XCTAssertNil(session.activity)
        XCTAssertFalse(session.give(task: "rm -rf"), "a shell is never given a task")
    }

    func testOneTaskStartsTheAgentInEveryConnectedFolder() async throws {
        let session = try canvas()
        let node = try XCTUnwrap(session.folders.first)
        let task = "Fix 'it' && $HOME\n--now"
        let opened = await session.launchConnected(task: task, in: browser)
        sessions += opened.compactMap(\.terminal)
        XCTAssertEqual(opened.count, 1)
        let started = URL(fileURLWithPath: node.path + "/started")
        let ran = await eventually { (try? String(contentsOf: started, encoding: .utf8))?.hasSuffix("--now\n") == true }
        XCTAssertTrue(ran)
        XCTAssertEqual(try String(contentsOf: started, encoding: .utf8), "\(node.path)\n--cd\n\(node.path)\n--\n\(task)\n")
        // Found again, and silent so far: named, not typed at.
        _ = await session.launchConnected(task: task, in: browser)
        XCTAssertTrue(browser.announcement?.contains(node.name) == true)
    }

    func testASessionLostToARestartComesBackInItsFolderAndOffersTheConversation() async throws {
        guard let tmux = TerminalSession.tmuxPath else { throw XCTSkip("tmux required") }
        let fixture = try canvas()
        let node = try XCTUnwrap(fixture.folders.first)
        let launched = await fixture.launch(node, agent: .codex, in: browser)
        let first = try XCTUnwrap(launched?.terminal)
        sessions.append(first)
        let started = URL(fileURLWithPath: node.path + "/started")
        let ran = await eventually { FileManager.default.fileExists(atPath: started.path) }
        XCTAssertTrue(ran)
        XCTAssertEqual(TerminalRecords[first.name]?.agent, .codex)
        let real = URL(fileURLWithPath: node.path).resolvingSymlinksInPath().path
        let followed = await eventually {
            TerminalRecords[first.name].map { URL(fileURLWithPath: $0.directory).resolvingSymlinksInPath().path } == real
        }
        XCTAssertTrue(followed)
        // What a restart of the Mac does to it: tmux's session gone, x's record not.
        first.terminate(preservingSession: true)
        let kill = try Process.run(URL(fileURLWithPath: tmux), arguments: ["-L", TerminalSession.tmuxServer, "kill-session", "-t", "=" + first.name])
        kill.waitUntilExit()
        try FileManager.default.removeItem(at: started)
        let back = TerminalSession(name: first.name)
        sessions.append(back)
        let offered = await eventually { back.view.visibleRowsText(0..<6).joined().contains("Codex") }
        XCTAssertTrue(offered)
        XCTAssertFalse(FileManager.default.fileExists(atPath: started.path), "nothing runs before you say so")
        back.view.send(txt: "\r")
        let resumed = await eventually { FileManager.default.fileExists(atPath: started.path) }
        XCTAssertTrue(resumed)
        let words = try String(contentsOf: started, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(words.first.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }, real)
        XCTAssertEqual(Array(words.dropFirst().prefix(2)), ["resume", "--last"])
        let running = await eventually { back.agentRunning == true }
        XCTAssertTrue(running)
    }

    func testAnAgentWhoseTabIsClosedIsHeardFoundAndStopped() async throws {
        guard TerminalSession.tmuxPath != nil else { throw XCTSkip("tmux required") }
        let project = try XCTUnwrap(try canvas().folders.first)
        let command = #"""
        printf '\033]7501;state=working:app=codex\007'
        until [ -e "$ZDOTDIR/ask" ]; do sleep 0.05; done
        printf '\033]7501;state=blocked:kind=permission:app=codex\007'
        read -r line
        """#
        let tab = browser.startAgent(in: project.path, command: command, label: "Agent")
        let first = try XCTUnwrap(tab.terminal), name = first.name
        sessions.append(first)
        let working = await eventually { first.activity == .working }
        XCTAssertTrue(working)
        browser.newTab()
        browser.close(tab)
        XCTAssertNil(TerminalSession.open(name))
        XCTAssertEqual(TerminalSession.activity(of: name), .working, "what it said is kept")
        XCTAssertEqual(TerminalSession.agent(of: name), .codex)
        XCTAssertFalse(TerminalSession.waiting.contains(name))
        // It asks with no tab to ask in.
        FileManager.default.createFile(atPath: project.path + "/ask", contents: nil)
        let asked = await eventually { AgentWatch.shared.waiting.contains(name) }
        XCTAssertTrue(asked)
        await AgentWatch.shared.refresh()
        XCTAssertEqual(AgentWatch.shared.agents.filter { $0.name == name }.count, 1)
        browser.showNextWaitingAgent()
        let back = try XCTUnwrap(browser.active?.terminal)
        sessions.append(back)
        XCTAssertEqual(back.name, name)
        XCTAssertEqual(back.activity, .waiting, "the tab takes over what was heard")
        XCTAssertFalse(browser.closedTerminalSessions.contains(name))
        // Closed again, and stopped from the list.
        let tabs = browser.tabs.count
        browser.close(try XCTUnwrap(browser.active))
        XCTAssertEqual(browser.tabs.count, tabs - 1)
        XCTAssertTrue(TerminalSession.waiting.contains(name))
        browser.forgetClosedTerminal(name)
        AgentWatch.shared.stop(name)
        XCTAssertFalse(TerminalSession.waiting.contains(name))
        XCTAssertFalse(browser.closedTerminalSessions.contains(name))
        await AgentWatch.shared.refresh()
        XCTAssertFalse(AgentWatch.shared.agents.contains { $0.name == name })
        let gone = await eventually { !Self.lives(name) }
        XCTAssertTrue(gone)
        browser.showNextWaitingAgent()
        XCTAssertEqual(browser.announcement, AppLocalization.text("No agent is waiting for you"))
    }

    func testAnAgentIsWhereItWasOnceXOpensAgain() async throws {
        guard TerminalSession.tmuxPath != nil else { throw XCTSkip("tmux required") }
        let project = try XCTUnwrap(try canvas().folders.first)
        // Waits, then works in sight, then works without a sign of it.
        let command = #"""
        printf '\033]7501;state=blocked:kind=permission:app=codex\007'
        until [ -e "$ZDOTDIR/go" ]; do sleep 0.05; done
        printf '\033]7501;state=working:app=codex\007'
        until [ -e "$ZDOTDIR/quiet" ]; do printf .; sleep 0.2; done
        read -r line
        """#
        let tab = browser.startAgent(in: project.path, command: command, label: "Agent")
        let session = try XCTUnwrap(tab.terminal), name = session.name
        sessions.append(session)
        let asked = await eventually { TerminalRecords[name]?.activity == .waiting }
        XCTAssertTrue(asked)
        browser.newTab()
        browser.close(tab)
        // Nobody listens, as with x closed; the agent lives on.
        func reopen(settled: Bool) async {
            TerminalSession.follow([])
            XCTAssertNil(TerminalSession.activity(of: name))
            await AgentWatch.shared.refresh(recalling: true, settled: settled)
        }
        await reopen(settled: false)
        XCTAssertEqual(TerminalSession.activity(of: name), .waiting)
        XCTAssertEqual(TerminalSession.agent(of: name), .codex)
        XCTAssertTrue(TerminalSession.waiting.contains(name))
        // What it says next is heard as ever, and written down with no tab.
        try await Task.sleep(for: .milliseconds(600))
        FileManager.default.createFile(atPath: project.path + "/go", contents: nil)
        let works = await eventually { TerminalRecords[name]?.activity == .working }
        XCTAssertTrue(works)
        await reopen(settled: false)
        XCTAssertNil(TerminalSession.activity(of: name), "it may have finished since")
        await reopen(settled: true)
        XCTAssertEqual(TerminalSession.activity(of: name), .working, "its pane still moves")
        FileManager.default.createFile(atPath: project.path + "/quiet", contents: nil)
        try await Task.sleep(for: .seconds(3.5))
        await reopen(settled: true)
        XCTAssertNil(TerminalSession.activity(of: name))
        browser.forgetClosedTerminal(name)
        AgentWatch.shared.stop(name)
    }

    func testClosingATabSaysItsAgentGoesOnAndStopsItIfAsked() async throws {
        guard TerminalSession.tmuxPath != nil else { throw XCTSkip("tmux required") }
        let project = try XCTUnwrap(try canvas().folders.first)
        let place = (project.path as NSString).lastPathComponent
        let tabs = (0..<3).map { _ in browser.startAgent(in: project.path, command: "read -r line", label: "Agent") }
        let made = tabs.compactMap(\.terminal)
        sessions += made
        let alive = await eventually { made.allSatisfy { Self.lives($0.name) } }
        XCTAssertTrue(alive)
        let shell = browser.newTerminalTab()
        sessions.append(try XCTUnwrap(shell.terminal))
        // A shell with no agent goes without a word.
        browser.close(shell)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(browser.announcedAgents.isEmpty)
        browser.close(tabs[0])
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(browser.announcedAgents, [made[0].name])
        XCTAssertTrue(browser.announcement?.contains(place) == true)
        XCTAssertTrue(Self.lives(made[0].name), "it goes on until told")
        browser.stopAnnouncedAgents()
        let first = await eventually { !Self.lives(made[0].name) }
        XCTAssertTrue(first)
        XCTAssertFalse(browser.closedTerminalSessions.contains(made[0].name))
        XCTAssertTrue(browser.announcedAgents.isEmpty)
        // Closed together, said once.
        browser.close(tabs[1])
        browser.close(tabs[2])
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(browser.announcedAgents, [made[1].name, made[2].name])
        await AgentWatch.shared.refresh()
        XCTAssertTrue(Set(AgentWatch.shared.withoutTab.map(\.name)).isSuperset(of: [made[1].name, made[2].name]))
        let was = Ask.testing
        defer { Ask.testing = was }
        Ask.testing = false
        AgentWatch.shared.askToStopWithoutTab()
        XCTAssertTrue(Self.lives(made[1].name))
        Ask.testing = true
        AgentWatch.shared.askToStopWithoutTab()
        let rest = await eventually { !Self.lives(made[1].name) && !Self.lives(made[2].name) }
        XCTAssertTrue(rest)
        XCTAssertTrue(AgentWatch.shared.withoutTab.isEmpty)
    }

    func testACanvasFoldsItsTerminalsAwayAndNamesThemByFolder() async throws {
        let wasSidebar = Shared.prefs.sidebar, wasGroups = Shared.prefs.usesTabGroups
        defer { Shared.prefs.sidebar = wasSidebar; Shared.prefs.usesTabGroups = wasGroups }
        Shared.prefs.sidebar = true
        Shared.prefs.usesTabGroups = true
        // The canvas the terminals belong to, open in a tab of this window.
        let board = try canvas()
        let head = browser.newTab()
        XCTAssertTrue(head.openCanvas(id: board.id))
        let session = try XCTUnwrap(head.canvas), node = try XCTUnwrap(session.folders.first)
        let one = await session.launch(node, agent: .codex, in: browser)
        let two = await session.launch(node, agent: .codex, another: true, in: browser)
        let first = try XCTUnwrap(one), second = try XCTUnwrap(two)
        sessions += [first, second].compactMap(\.terminal)
        // One ended before tmux had made it would be made after all.
        let made = await eventually { self.sessions.allSatisfy { Self.lives($0.name) } }
        XCTAssertTrue(made || TerminalSession.tmuxPath == nil)
        let place = (node.path as NSString).lastPathComponent
        XCTAssertEqual(first.label, place, "its folder, not the program's words")
        XCTAssertEqual(second.label, place + " 2")
        XCTAssertEqual(first.terminal?.liveAgent, .codex)
        first.name = "Mine"
        XCTAssertEqual(first.label, "Mine")
        first.name = nil
        let other = browser.newTab()
        other.draft = "kept"
        browser.select(other)
        XCTAssertEqual(browser.looseRow.filter { $0 === first || $0 === second }.count, 2)
        let all = Set(browser.tabs.map(\.id))
        browser.foldCanvas(head)
        XCTAssertFalse(browser.looseRow.contains { $0 === first || $0 === second })
        XCTAssertFalse(browser.shownTabs.contains { $0 === first }, "the keys pass over them too")
        // The one you are on keeps its row.
        browser.select(second)
        XCTAssertTrue(browser.looseRow.contains { $0 === second })
        XCTAssertFalse(browser.looseRow.contains { $0 === first })
        // Counted among the rows in sight, a tab still goes where it is let go.
        browser.select(other)
        let to = try XCTUnwrap(browser.looseRow.firstIndex { $0 === head })
        browser.move(other, within: nil, to: browser.looseSlot(to))
        XCTAssertLessThan(try XCTUnwrap(browser.tabs.firstIndex { $0 === other }), try XCTUnwrap(browser.tabs.firstIndex { $0 === head }))
        XCTAssertEqual(browser.looseSlot(browser.looseRow.count), browser.looseRow.count + 2, "past the last row is past them all")
        // Put in order again with them out of sight, none is lost, with
        // groups or without, and none from what is written down.
        browser.newTab()
        XCTAssertTrue(all.isSubset(of: browser.tabs.map(\.id)))
        Shared.prefs.usesTabGroups = false
        XCTAssertFalse(browser.looseRow.contains { $0 === first })
        browser.moveDisplayedTab(other, to: browser.looseSlot(0) + browser.pinnedCount)
        XCTAssertTrue(all.isSubset(of: browser.tabs.map(\.id)))
        Shared.prefs.usesTabGroups = true
        XCTAssertTrue(all.isSubset(of: browser.tabs.map(\.id)))
        XCTAssertEqual(browser.allRows().values.reduce(into: Set<String>()) { $0.formUnion($1.terminalSessions) }
            .intersection([first, second].compactMap { $0.terminal?.name }).count, 2)
        XCTAssertEqual(browser.canvasTerminals()[head.id]?.count, 2)
        // Remembered with the canvas, and only the sidebar folds.
        XCTAssertTrue(CanvasSession(id: board.id).rowsFolded)
        Shared.prefs.sidebar = false
        XCTAssertTrue(browser.foldedAway.isEmpty)
        Shared.prefs.sidebar = true
        browser.foldCanvas(head)
        XCTAssertFalse(CanvasSession(id: board.id).rowsFolded)
        XCTAssertTrue(browser.looseRow.contains { $0 === first })
    }

    func testAnAgentTypedAtThePromptIsForgottenWhenItLeaves() async throws {
        guard TerminalSession.tmuxPath != nil else { throw XCTSkip("tmux required") }
        let project = try XCTUnwrap(try canvas().folders.first)
        let tab = browser.newTerminalTab(in: project.path)
        let session = try XCTUnwrap(tab.terminal)
        sessions.append(session)
        let known = await eventually { session.directory != nil }
        XCTAssertTrue(known)
        session.view.send(txt: "printf '\\033]777;search-claude-waiting\\007'; cat\r")
        let waiting = await eventually { session.activity == .waiting }
        XCTAssertTrue(waiting)
        // tmux looks once a second: long enough to see what runs in front.
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(session.activity, .waiting)
        session.view.send(txt: "\u{4}")
        let left = await eventually { session.activity == nil }
        XCTAssertTrue(left, "the shell is in front again")
        XCTAssertFalse(TerminalSession.waiting.contains(session.name))
    }

    private static func lives(_ name: String) -> Bool {
        guard let tmux = TerminalSession.tmuxPath,
              let ask = try? Process.run(URL(fileURLWithPath: tmux), arguments: ["-L", TerminalSession.tmuxServer, "has-session", "-t", "=" + name]) else { return false }
        ask.waitUntilExit()
        return ask.terminationStatus == 0
    }

    func testAPrivateTerminalIsNeverWrittenDown() async throws {
        let tab = browser.newTerminalTab(in: TestWorld.home.path, shy: true)
        let session = try XCTUnwrap(tab.terminal)
        sessions.append(session)
        if TerminalSession.tmuxPath != nil {
            let known = await eventually { session.directory != nil }
            XCTAssertTrue(known)
        }
        XCTAssertNil(TerminalRecords[session.name])
    }

    func testATerminalOpenedBesideAnotherStartsInItsFolder() async throws {
        guard TerminalSession.tmuxPath != nil else { throw XCTSkip("tmux required") }
        let folder = TestWorld.home.appendingPathComponent("beside")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = try XCTUnwrap(browser.newTerminalTab(in: folder.path).terminal)
        sessions.append(first)
        let known = await eventually { first.directory?.hasSuffix("/beside") == true }
        XCTAssertTrue(known)
        let second = try XCTUnwrap(browser.newTerminalTab().terminal)
        sessions.append(second)
        let same = await eventually { second.directory == first.directory }
        XCTAssertTrue(same)
    }

    private func canvas(path: String? = nil, linkedTo name: String? = nil) throws -> CanvasSession {
        let id = UUID().uuidString.lowercased()
        let folder = Store.file("canvas")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let project = TestWorld.home.appendingPathComponent("Proyek '\(id)' $5")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        // A login shell that changes directory, with local stand-ins for the CLIs.
        // No dependency on an installed agent, user account, or shell configuration.
        let shell = project.appendingPathComponent("shell")
        try "#!/bin/sh\nexport ZDOTDIR=\"$(dirname \"$0\")\"\nexec /bin/zsh \"$@\"\n".write(to: shell, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shell.path)
        let setup = #"""
        cd /
        codex() {
            printf '%s\n' "$PWD" "$@" > "$ZDOTDIR/started"
            while [[ ! -f "$ZDOTDIR/finish" ]]; do sleep 0.05; done
        }
        claude() { codex claude; }
        opencode() { return 127; }
        """#
        try setup.write(to: project.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
        let previous = ProcessInfo.processInfo.environment["SHELL"]
        restoreShell = {
            if let previous { setenv("SHELL", previous, 1) } else { unsetenv("SHELL") }
        }
        setenv("SHELL", shell.path, 1)
        var node = CanvasNode(name: "Fixture", path: path ?? project.path, x: 0, y: 0)
        if let name { node.terminals = ["codex": name] }
        struct Fixture: Encodable { let folders: [CanvasNode] }
        try JSONEncoder().encode(Fixture(folders: [node])).write(to: folder.appendingPathComponent("canvas-\(id).json"))
        return CanvasSession(id: id)
    }

    private func eventually(_ predicate: () async -> Bool) async -> Bool {
        for _ in 0..<80 {
            if await predicate() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}
