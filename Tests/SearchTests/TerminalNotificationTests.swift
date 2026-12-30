import Foundation
import XCTest
@testable import Search

final class TerminalNotificationTests: XCTestCase {
    func testOnlyOneNoticePerCodexTurnAndNoneOnExit() {
        var turns = TerminalTurns()
        func send(_ value: String) -> TerminalNotice? {
            turns.receive(value, code: 7501, launch: .codex)
        }
        XCTAssertNil(send("?"))
        XCTAssertNil(send("state=idle:app=codex"))
        XCTAssertNil(send("state=working:app=codex"))
        XCTAssertNil(send("state=done:id=child:app=codex"))
        XCTAssertEqual(send("state=blocked:kind=permission:app=codex"), TerminalNotice(agent: .codex, event: .waiting))
        XCTAssertNil(send("state=blocked:kind=permission:app=codex"), "one question, one notice")
        XCTAssertNil(send("state=working:app=codex"))
        XCTAssertEqual(send("state=done:app=codex"), TerminalNotice(agent: .codex, event: .done))
        XCTAssertNil(send("state=done:app=codex"))
        XCTAssertNil(send("state=working:app=codex"))
        XCTAssertEqual(send("app=codex:state=done"), TerminalNotice(agent: .codex, event: .done))
        XCTAssertNil(send("state=clear"))
        var exited = false
        XCTAssertNil(turns.receive("search-agent-failed", code: 777, launch: .codex) { exited = true })
        XCTAssertTrue(exited)
        XCTAssertNil(turns.receive("search-agent-finished", code: 777, launch: .codex))
    }

    func testOpenCodeRequiresWorkBeforeReturningToIdle() {
        var turns = TerminalTurns()
        func send(_ value: String) -> TerminalNotice? {
            turns.receive(value, code: 7501, launch: nil)
        }
        XCTAssertNil(send("state=idle:app=opencode"))
        for _ in 1...2 {
            XCTAssertNil(send("state=working:app=opencode:title=cHJpdmF0ZQ=="))
            XCTAssertNil(send("state=working:id=ses_1:app=opencode"))
            XCTAssertNil(send("state=clear:id=ses_1"))
            let notice = send("state=idle:app=opencode")
            XCTAssertEqual(notice, TerminalNotice(agent: .opencode, event: .done))
            XCTAssertEqual(notice?.body, AppLocalization.text("The agent is ready again. See the result in the Terminal."))
            XCTAssertNil(send("state=idle:app=opencode"))
        }
        XCTAssertEqual(send("state=error:app=opencode"), TerminalNotice(agent: .opencode, event: .error))
        XCTAssertNil(send("state=idle:app=opencode"))
    }

    func testClaudeCodeWithNativeStatusOrStopHookReportsEachTurnOnce() {
        var native = TerminalTurns(), hooked = TerminalTurns()
        let done = TerminalNotice(agent: .claude, event: .done)
        for _ in 1...2 {
            XCTAssertNil(native.receive("state=working:app=claude-code", code: 7501, launch: nil))
            XCTAssertEqual(native.receive("state=done:app=claude-code", code: 7501, launch: nil), done)
            XCTAssertNil(native.receive("state=done:app=claude-code", code: 7501, launch: nil))
            XCTAssertEqual(hooked.receive("search-claude-stop", code: 777, launch: .claude), done)
        }
        XCTAssertNil(hooked.receive("search-agent-finished", code: 777, launch: .claude))
    }

    func testClaudeHookAndNativeStatusDescribeOneTurnInEitherOrder() {
        var turns = TerminalTurns()
        for (state, hook, event) in [("done", "stop", TerminalNotice.Event.done), ("error", "error", .error)] {
            for hookFirst in [true, false] {
                XCTAssertNil(turns.receive("state=working:app=claude-code", code: 7501, launch: nil))
                let signals = [("search-claude-" + hook, 777), ("state=\(state):app=claude-code", 7501)]
                let notices = (hookFirst ? signals : signals.reversed()).compactMap {
                    turns.receive($0.0, code: $0.1, launch: nil)
                }
                XCTAssertEqual(notices, [TerminalNotice(agent: .claude, event: event)])
            }
        }
        XCTAssertNil(turns.receive("state=clear", code: 7501, launch: nil))
        XCTAssertEqual(turns.receive("search-claude-error", code: 777, launch: nil),
                       TerminalNotice(agent: .claude, event: .error))
    }

    func testActivityFollowsEachAgentsOwnWords() {
        var turns = TerminalTurns()
        func send(_ value: String) { _ = turns.receive(value, code: 7501, launch: nil) }
        XCTAssertNil(turns.activity)
        for (state, activity) in [("idle", AgentActivity.ready), ("working", .working), ("blocked", .waiting),
                                  ("done", .done), ("error", .error)] {
            send("state=\(state):app=codex")
            XCTAssertEqual(turns.activity, activity)
            XCTAssertEqual(turns.activity?.takesTask, activity != .waiting)
        }
        XCTAssertEqual(turns.agent, .codex)
        send("state=clear")
        XCTAssertNil(turns.activity)
        XCTAssertNil(turns.agent)
    }

    func testClaudesHooksSayWhenItWaitsAndWhenItGoesOn() {
        var turns = TerminalTurns()
        func hook(_ word: String) -> TerminalNotice? { turns.receive("search-claude-" + word, code: 777, launch: nil) }
        let id = "11111111-2222-4333-8444-555555555555"
        XCTAssertNil(hook("ready:" + id))
        XCTAssertEqual(turns.activity, .ready)
        XCTAssertEqual(turns.conversation, id)
        XCTAssertNil(hook("working:; rm -rf ~"))
        XCTAssertEqual(turns.conversation, id, "only an id is ever kept")
        XCTAssertNil(hook("resumed"), "a tool nobody was asked about changes nothing")
        XCTAssertEqual(turns.activity, .working)
        // The permission's own hook, then the notification six seconds on.
        XCTAssertEqual(hook("waiting"), TerminalNotice(agent: .claude, event: .waiting))
        XCTAssertNil(hook("waiting"))
        XCTAssertEqual(turns.activity, .waiting)
        turns.answered()
        XCTAssertEqual(turns.activity, .working)
        XCTAssertEqual(hook("waiting"), TerminalNotice(agent: .claude, event: .waiting))
        XCTAssertNil(hook("resumed"))
        XCTAssertEqual(turns.activity, .working)
        XCTAssertEqual(hook("stop"), TerminalNotice(agent: .claude, event: .done))
        XCTAssertEqual(turns.activity, .done)
        turns.answered()
        XCTAssertEqual(turns.activity, .done, "a key at its prompt answers nothing")
        XCTAssertNil(hook("unknown"))
    }

    func testBundledHooksSayOnlyWordsTheTerminalKnows() throws {
        let folder = try XCTUnwrap(TerminalSession.bundled("search-terminal", holding: "hooks/hooks.json"))
        struct File: Decodable {
            struct Group: Decodable { struct Hook: Decodable { let command: String }; let hooks: [Hook] }
            let hooks: [String: [Group]]
        }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: URL(fileURLWithPath: folder + "/hooks/hooks.json")))
        let said = ["SessionStart": AgentActivity.ready, "UserPromptSubmit": .working, "PermissionRequest": .waiting,
                    "Notification": .waiting, "PreToolUse": .waiting, "Stop": .done, "StopFailure": .error, "Interrupt": .ready]
        for (event, activity) in said {
            let command = try XCTUnwrap(file.hooks[event]?.first?.hooks.first?.command)
            let process = Process(), input = Pipe(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", command]
            process.standardInput = input
            process.standardOutput = output
            try process.run()
            input.fileHandleForWriting.write(Data(#"{"cwd":"/a \"b\"","session_id":"11111111-2222-4333-8444-555555555555"}"#.utf8))
            try input.fileHandleForWriting.close()
            let answer = try JSONDecoder().decode([String: String].self, from: output.fileHandleForReading.readDataToEndOfFile())
            let sequence = try XCTUnwrap(answer["terminalSequence"])
            XCTAssertTrue(sequence.hasPrefix("\u{1b}]777;") && sequence.hasSuffix("\u{7}"), event)
            var turns = TerminalTurns()
            _ = turns.receive(String(sequence.dropFirst(6).dropLast()), code: 777, launch: nil)
            XCTAssertEqual(turns.activity, activity, event)
            if event == "SessionStart" { XCTAssertNotNil(turns.conversation) }
        }
    }

    func testTheSubscriptionsLineIsReadApartFromOutput() {
        var stream = TmuxTurnStream()
        var values: [String] = [], records: [String] = []
        let input = """
        %begin 1 2 0
        %end 1 2 0
        %subscription-changed search $0 - - - : running|/tmp/a : b
        %output %1 %subscription-changed search : no
        %subscription-changed other $0 - - - : no
        %output %1 \\033]7501;state=done:app=codex\\007

        """
        for byte in input.utf8 { stream.feed(Data([byte]), status: { values.append($0) }) { records.append($2) } }
        XCTAssertEqual(values, ["running|/tmp/a : b"])
        XCTAssertEqual(records, ["state=done:app=codex"])
    }

    func testOnlyRecognizedRootReportsOrLaunchExitNotify() {
        var turns = TerminalTurns()
        XCTAssertNil(turns.receive("state=done:app=unknown", code: 7501, launch: .codex))
        XCTAssertNil(turns.receive("state=done:app=codex:id=", code: 7501, launch: .codex))
        XCTAssertNil(turns.receive("state=done:app=codex:id = child", code: 7501, launch: .codex))
        XCTAssertNil(turns.receive("notify;title;message", code: 777, launch: .codex))
        XCTAssertEqual(turns.receive("search-agent-finished", code: 777, launch: .codex),
                       TerminalNotice(agent: .codex, event: .exited))
        XCTAssertNil(turns.receive("search-agent-finished", code: 777, launch: .codex))
    }

    func testControlRecordsCanSplitBetweenReadsAndPanes() {
        var stream = TmuxTurnStream()
        var results: [String] = []
        let input = #"""
        %window-renamed @0 \033]7501;state=done:app=codex\007
        %output %10 \033[1m\033]7501;state=do
        %output %2 \033]777;search-claude-stop\007
        %output %10 ne:app=codex\033
        %output %10 \134\033]7501;state=working:app=opencode\007\033
        %output %10 ]7501;state=idle:app=opencode\007
        """# + "\n"
        for byte in input.utf8 {
            stream.feed(Data([byte])) { pane, code, payload in results.append("\(pane)/\(code)/\(payload)") }
        }
        XCTAssertEqual(results, ["2/777/search-claude-stop", "10/7501/state=done:app=codex",
                                 "10/7501/state=working:app=opencode", "10/7501/state=idle:app=opencode"])
    }

    func testIncompleteEscapeAfterLargeRedrawIsRetained() {
        let redraw = String(repeating: #"\033[0m"#, count: 800)
        let record = #"\033]7501;state=done:app=codex\007"#
        for split in record.indices {
            var stream = TmuxTurnStream()
            let input = "%output %0 \(redraw)\(record[..<split])\n%output %0 \(record[split...])\n"
            var results: [String] = []
            stream.feed(Data(input.utf8)) { _, _, payload in results.append(payload) }
            XCTAssertEqual(results, ["state=done:app=codex"], "split after \(record[..<split])")
        }
    }

    func testTmuxWrappedHookAndLiteralShellText() {
        var stream = TmuxTurnStream()
        let input = #"""
        %output %4 printf '\134033]777;search-claude-stop\134007'
        %output %4 \033Ptmux;\033\033]777;search-claude-stop\007\033\134
        %output %4 \033Ptmux;\033\033]7501;state=done:app=codex\033
        %output %4 \033\134\033\134
        %output %4 \033]7501;;state=done:app=codex\007
        %output %4 \033]777;;search-claude-stop\007
        """# + "\n"
        var results: [String] = []
        stream.feed(Data(input.utf8)) { _, _, payload in results.append(payload) }
        XCTAssertEqual(results, ["search-claude-stop", "state=done:app=codex"])
    }
}
