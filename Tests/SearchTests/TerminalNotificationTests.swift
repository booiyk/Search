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
        XCTAssertNil(send("state=blocked:kind=permission:app=codex"))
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
