import AppKit
import WebKit
import XCTest
@testable import Search

/// What the canvas and the terminals do around the agents themselves.
@MainActor
final class AgentWorkspaceTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    // MARK: how each agent is started

    func testLinesCarryTheTaskAndTheConversationAsData() {
        let was = Shared.prefs.agents
        defer { Shared.prefs.agents = was }
        Shared.prefs.agents = false
        let task = "it's; $(rm)"
        let quoted = TerminalSession.shellQuote(task)
        XCTAssertEqual(CanvasAgent.codex.line(), CanvasAgent.codex.command)
        XCTAssertEqual(CanvasAgent.codex.line(prompt: task), CanvasAgent.codex.command + " -- " + quoted)
        XCTAssertEqual(CanvasAgent.claude.line(prompt: task), "claude -- " + quoted)
        XCTAssertEqual(CanvasAgent.opencode.line(prompt: task), "opencode --prompt=" + quoted)
        XCTAssertFalse(CanvasAgent.custom.takesTask)
        XCTAssertEqual(CanvasAgent.claude.line(resuming: "abc"), "claude --resume 'abc'")
        XCTAssertEqual(CanvasAgent.claude.line(resuming: nil), "claude --continue")
        XCTAssertEqual(CanvasAgent.codex.line(resuming: nil), "codex resume --last")
        XCTAssertNil(CanvasAgent.custom.line(resuming: nil))
    }

    func testTheBrowserIsHandedOverOnlyWithTheSettingOn() throws {
        let was = Shared.prefs.agents
        defer { Shared.prefs.agents = was }
        Shared.prefs.agents = false
        XCTAssertNil(AgentBrowserTools.server)
        XCTAssertNil(AgentBrowserTools.claudePlugin)
        Shared.prefs.agents = true
        let server = try XCTUnwrap(AgentBrowserTools.server)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: server))
        XCTAssertTrue(CanvasAgent.codex.line().contains("mcp_servers.search.command="))
        XCTAssertTrue(CanvasAgent.opencode.line().contains("--standalone"))
        XCTAssertEqual(CanvasAgent.claude.line(), "claude", "a plugin in its environment, not its line")
        // Its settings line is JSON whatever the path holds.
        let odd = AgentBrowserTools.opencode("/a \"b\"/c").before
        XCTAssertTrue(odd.contains(#"["/a \"b\"/c"]"#))
    }

    // MARK: the list of agents

    func testTheListKnowsAnAgentStartedHereAndOneTypedAtThePrompt() {
        let text = """
        t-a|running|%1|100|zsh|/tmp/one
        t-b||%2|200|claude|/tmp/two | three
        t-c||%3|100|zsh|/tmp
        t-d|finished|%4|100|zsh|/tmp
        t-e|finished|%5|100|codex|/tmp
        t-b||%6|100|codex|/tmp/another pane
        t-f||%7|100|node|/tmp
        broken
        """
        let listed = LiveAgent.parse(text)
        XCTAssertEqual(listed[1].id, 2)
        XCTAssertEqual(listed[1].moved, 200)
        XCTAssertEqual(listed.map(\.agent), [LiveAgent(name: "t-a", agent: nil, folder: "/tmp/one"),
                                LiveAgent(name: "t-b", agent: .claude, folder: "/tmp/two | three"),
                                LiveAgent(name: "t-e", agent: .codex, folder: "/tmp")])
        XCTAssertEqual(LiveAgent.parse(text, heard: { $0 == "t-f" }).last?.agent, LiveAgent(name: "t-f", agent: nil, folder: "/tmp"))
    }

    func testAWaitIsTimedFromWhenItBegan() {
        let log = TerminalTurnLog()
        func say(_ word: String) {
            _ = log.panes[1, default: TerminalTurns()].receive("search-claude-" + word, code: 777, launch: nil)
            log.spoke(1)
        }
        say("waiting")
        let began = log.since
        say("waiting")
        XCTAssertEqual(log.since, began, "still the same wait")
        say("resumed")
        XCTAssertEqual(log.activity, .working)
        XCTAssertGreaterThan(log.since, began)
        log.forget()
        XCTAssertNil(log.activity)
    }

    // MARK: git

    func testAFoldersRepositoryIsReadWithoutTouchingIt() async throws {
        let text = """
        # branch.oid 0123456789abcdef
        # branch.head canvas
        # branch.upstream origin/canvas
        # branch.ab +2 -1
        1 .M N... 100644 100644 100644 a a file
        ? new
        """
        let read = try XCTUnwrap(FolderGit.parse(text))
        XCTAssertEqual(read, FolderGit(branch: "canvas", changed: 2, ahead: 2, behind: 1))
        XCTAssertEqual(read.line, "canvas · " + AppLocalization.format("%@ changed", 2) + " · ↑2 ↓1")
        XCTAssertEqual(FolderGit.parse("# branch.oid 0123456789\n# branch.head (detached)")?.line, "0123456")
        XCTAssertNil(FolderGit.parse(""))

        guard let git = FolderGit.tool else { throw XCTSkip("git required") }
        let folder = TestWorld.home.appendingPathComponent("repo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let none = await FolderGit.read(folder.path)
        XCTAssertNil(none)
        let made = try Process.run(URL(fileURLWithPath: git), arguments: ["init", "-q", "-b", "trunk", folder.path])
        made.waitUntilExit()
        // A monitor the repository names would run a program of its choosing.
        let ran = folder.path + "/ran"
        let set = try Process.run(URL(fileURLWithPath: git), arguments: ["-C", folder.path, "config", "core.fsmonitor", "touch '\(ran)'; false"])
        set.waitUntilExit()
        try Data().write(to: folder.appendingPathComponent("a"))
        let found = await FolderGit.read(folder.path)
        XCTAssertEqual(found, FolderGit(branch: "trunk", changed: 1))
        XCTAssertFalse(FileManager.default.fileExists(atPath: ran))
    }

    // MARK: several canvases

    func testCanvasesAreMadeNamedListedAndThrownAway() throws {
        let one = CanvasSession.create(), two = CanvasSession.create()
        let titles = CanvasSession.saved().filter { [one, two].contains($0.id) }.map(\.title)
        XCTAssertEqual(Set(titles).count, 2, "each a name of its own")
        let canvas = CanvasSession(id: one)
        XCTAssertTrue(canvas.folders.isEmpty)
        canvas.rename("  Website ")
        canvas.rename("   ")
        XCTAssertEqual(CanvasSession(id: one).title, "Website")
        XCTAssertTrue(canvas.discard())
        canvas.rename("Back from the dead")
        XCTAssertFalse(CanvasSession.saved().contains { $0.id == one })
        XCTAssertTrue(CanvasSession(id: two).discard())
        let hidden = CanvasSession(id: two, privateTab: true)
        XCTAssertFalse(hidden.discard())
    }

    func testEachCanvasHasOneTabAndItsOwnName() throws {
        let browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        browser.newTab()
        defer { browser.closeAll(preservingTerminals: false) }
        browser.newCanvas()
        let first = try XCTUnwrap(browser.active), canvas = try XCTUnwrap(first.canvas)
        defer { _ = canvas.discard() }
        XCTAssertEqual(first.label, canvas.title)
        browser.newTab()
        browser.openCanvas(canvas.id)
        XCTAssertTrue(browser.active === first)
        XCTAssertEqual(browser.tabs.filter { $0.canvas?.id == canvas.id }.count, 1)
        browser.deleteCanvas(canvas)
        XCTAssertFalse(browser.tabs.contains { $0.canvas?.id == canvas.id })
    }

    func testOnlyFoldersLandOnTheCanvas() throws {
        let canvas = CanvasSession(id: UUID().uuidString.lowercased())
        defer { _ = canvas.discard() }
        let folder = TestWorld.home.appendingPathComponent("dropped-\(canvas.id)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("a.txt")
        try Data().write(to: file)
        XCTAssertFalse(canvas.drop([file]))
        XCTAssertFalse(canvas.canUndo)
        XCTAssertTrue(canvas.drop([file, folder]))
        XCTAssertEqual(canvas.folders.map(\.path), [folder.path])
    }

    // MARK: to the terminal

    func testADroppedPathIsReadBackByAShellAsItWas() throws {
        for name in ["plain.txt", "with space", "it's $HOME `x` \"q\" (1) & ;*?", "日本 é.png", "back\\slash"] {
            let typed = try XCTUnwrap(SearchTerminalView.typedPath("/tmp/" + name))
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-f", "-c", "printf %s " + typed]
            process.standardOutput = output
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "/tmp/" + name)
        }
        XCTAssertNil(SearchTerminalView.typedPath("/tmp/a\nrm -rf"))
        XCTAssertNil(SearchTerminalView.typedPath("/tmp/a\u{1b}[A"))
    }

    func testAPagesErrorsAreKeptForTheAgent() async throws {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(
            WKUserScript(source: PageErrors.script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200), configuration: configuration)
        web.loadHTMLString("<script>console.error('one', {a: 1}); Promise.reject(new Error('two')); throw new Error('three')</script>",
                           baseURL: URL(string: "http://localhost:3000/"))
        var errors: [String] = []
        for _ in 0..<100 where errors.count < 3 {
            try await Task.sleep(for: .milliseconds(50))
            errors = (try? await web.evaluateJavaScript(PageErrors.read, in: nil, contentWorld: .page)) as? [String] ?? []
        }
        XCTAssertTrue(errors.contains(#"console.error: one {"a":1}"#), "\(errors)")
        XCTAssertTrue(errors.contains { $0.contains("two") }, "\(errors)")
        XCTAssertTrue(errors.contains { $0.contains("three") }, "\(errors)")
        let url = try XCTUnwrap(URL(string: "http://localhost:3000/"))
        XCTAssertEqual(PageErrors.text(["a", "b"], at: url), "Errors on http://localhost:3000/:\n- a\n- b\n")
        XCTAssertNil(PageErrors.text([], at: url))
    }

    func testPagePicturesGoAfterADay() throws {
        let old = try PageShots.keep(Data([1]))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -25 * 3600)], ofItemAtPath: old.path)
        let new = try PageShots.keep(Data([2]), now: Date(timeIntervalSinceNow: 1))
        defer { try? FileManager.default.removeItem(at: new) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: new.path))
        let mode = try FileManager.default.attributesOfItem(atPath: PageShots.folder.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700)
    }

    // MARK: daily copies

    func testADaysCopyBringsHistoryBookmarksAndCanvasesBack() throws {
        let files = FileManager.default
        Backups.wipe()
        defer { Backups.wipe() }
        let history = Store.file("history-copytest.json"), canvas = Store.file("canvas/canvas-copytest.json")
        try files.createDirectory(at: Store.file("canvas"), withIntermediateDirectories: true)
        defer { for file in [history, canvas] { try? files.removeItem(at: file) } }
        try Data("old".utf8).write(to: history)
        try Data("old".utf8).write(to: canvas)
        XCTAssertTrue(DailyCopies.make())
        XCTAssertFalse(DailyCopies.make(), "one a day")
        let day = try XCTUnwrap(DailyCopies.days().first)
        try Data("new".utf8).write(to: history)
        try Data("new".utf8).write(to: canvas)
        XCTAssertFalse(DailyCopies.ask(for: "../../etc"))
        DailyCopies.finishRestore()
        XCTAssertEqual(try Data(contentsOf: history), Data("new".utf8), "nothing asked for, nothing done")
        XCTAssertTrue(DailyCopies.ask(for: day))
        DailyCopies.finishRestore()
        XCTAssertEqual(try Data(contentsOf: history), Data("old".utf8))
        XCTAssertEqual(try Data(contentsOf: canvas), Data("old".utf8))
        XCTAssertEqual(try Data(contentsOf: DailyCopies.before.appendingPathComponent("history-copytest.json")), Data("new".utf8))
        try Data("later".utf8).write(to: history)
        DailyCopies.finishRestore()
        XCTAssertEqual(try Data(contentsOf: history), Data("later".utf8), "once")

        // A page taken out of history is in no copy either.
        DailyCopies.forgetHistory()
        let kept = Backups.folder.appendingPathComponent(day + "/data")
        XCTAssertFalse(files.fileExists(atPath: kept.appendingPathComponent("history-copytest.json").path))
        XCTAssertFalse(files.fileExists(atPath: DailyCopies.before.appendingPathComponent("history-copytest.json").path))
        XCTAssertTrue(files.fileExists(atPath: kept.appendingPathComponent("canvas/canvas-copytest.json").path))
        Backups.wipe()
        XCTAssertTrue(DailyCopies.days().isEmpty)
    }
}
