import Foundation
import os
import SwiftTerm

/// A turn can finish many times before the command returns to the shell.
struct TerminalNotice: Equatable {
    enum Event { case done, error, exited }
    let agent: CanvasAgent?
    let event: Event

    var title: String { agent?.title ?? "Terminal" }
    var body: String {
        switch event {
        // OpenCode returns to idle after both success and failure.
        case .done where agent == .opencode: return AppLocalization.text("The agent is ready again. See the result in the Terminal.")
        case .done: return AppLocalization.text("Task finished.")
        case .error: return AppLocalization.text("Something went wrong. Check the Terminal.")
        case .exited: return AppLocalization.text("The agent session ended.")
        }
    }
}

/// Only the root record describes the user's turn. OpenCode also publishes
/// per-session records and repeats its root record during a single response.
struct TerminalTurns {
    private var states: [CanvasAgent: TerminalProgramStatusState] = [:]
    private var reported = false
    private var awaitingClaudeHook = false

    mutating func receive(_ payload: String, code: Int, launch: CanvasAgent?, onExit: () -> Void = {}) -> TerminalNotice? {
        if code == 777 {
            if payload == "search-claude-stop" || payload == "search-claude-error" {
                // Claude can also send native status for this same turn, in either order.
                if awaitingClaudeHook { awaitingClaudeHook = false; return nil }
                let failed = payload == "search-claude-error"
                states[.claude] = failed ? .error : .done
                reported = true
                return TerminalNotice(agent: .claude, event: failed ? .error : .done)
            }
            guard payload == "search-agent-finished" || payload == "search-agent-failed" else { return nil }
            onExit()
            guard !reported else { return nil }
            reported = true
            return TerminalNotice(agent: launch, event: payload == "search-agent-failed" ? .error : .exited)
        }
        guard code == 7501, payload.utf8.count <= 4087 else { return nil }
        var app: String?, state: String?
        for field in payload.split(separator: ":") {
            guard let equal = field.firstIndex(of: "=") else { continue }
            let key = field[..<equal].trimmingCharacters(in: .whitespacesAndNewlines)
            switch key {
            case "id": return nil
            case "app": app = field[field.index(after: equal)...].trimmingCharacters(in: .whitespacesAndNewlines)
            case "state": state = field[field.index(after: equal)...].trimmingCharacters(in: .whitespacesAndNewlines)
            default: break
            }
        }
        guard let state else { return nil }
        if state == "clear" { states.removeAll(); awaitingClaudeHook = false; return nil }
        guard let app, let agent = CanvasAgent(rawValue: app == "claude-code" ? "claude" : app),
              let next = TerminalProgramStatusState(rawValue: state) else { return nil }
        let previous = states.updateValue(next, forKey: agent)
        guard previous != next else { return nil }
        if agent == .claude { awaitingClaudeHook = next == .done || next == .error }
        switch next {
        case .done, .error: break
        case .idle where agent == .opencode && previous == .working: break
        default: return nil
        }
        reported = true
        return TerminalNotice(agent: agent, event: next == .error ? .error : .done)
    }
}

/// tmux consumes OSC before it reaches the terminal view. Its control client
/// exposes the original output, with ESC, BEL and backslash quoted in octal.
/// Keep only partial records, separately for panes whose output interleaves.
struct TmuxTurnStream {
    private var line = Data()
    private var pending: [Int: Data] = [:]
    private static let prefix = Data(#"\033]"#.utf8)
    // tmux passthrough doubles ESC in the string terminator.
    private static let endings = [Data(#"\007"#.utf8), Data(#"\033\134"#.utf8), Data(#"\033\033\134"#.utf8)]

    mutating func feed(_ data: Data, receive: (Int, Int, String) -> Void) {
        line.append(data)
        while let end = line.firstIndex(of: 10) {
            let row = line[..<end]
            line.removeSubrange(...end)
            guard row.starts(with: "%output %".utf8), let space = row.dropFirst(9).firstIndex(of: 32),
                  let pane = Int(String(decoding: row.dropFirst(9)[..<space], as: UTF8.self)) else { continue }
            var output = row[(space + 1)...]
            if let partial = pending.removeValue(forKey: pane) { output = partial + output }
            parse(output, pane: pane, receive: receive)
        }
        if line.count > 262144 { line.removeAll() }
    }

    private mutating func parse(_ output: Data, pane: Int, receive: (Int, Int, String) -> Void) {
        var rest = output
        while let start = rest.range(of: Self.prefix) {
            let record = rest[start.upperBound...]
            let escape = record.firstIndex(of: 92) ?? record.endIndex
            let tail = record[escape...]
            if let ending = Self.endings.first(where: { tail.starts(with: $0) }) {
                let fields = record[..<escape].split(separator: 59, maxSplits: 2, omittingEmptySubsequences: false)
                if fields.count == 2, fields[0].count <= 4, fields[1].count <= 4087,
                   let code = Int(String(decoding: fields[0], as: UTF8.self)), code == 7501 || code == 777 {
                    receive(pane, code, String(decoding: fields[1], as: UTF8.self))
                }
                rest = tail.dropFirst(ending.count)
            } else if Self.endings.contains(where: { $0.starts(with: tail) }) {
                if record.count <= 4100 { pending[pane] = Data(rest[start.lowerBound...]) }
                return
            } else {
                rest = tail
            }
        }
        // The ESC and ] of the next OSC may arrive in separate pane writes.
        if let slash = rest.suffix(Self.prefix.count - 1).lastIndex(of: 92), Self.prefix.starts(with: rest[slash...]) {
            pending[pane] = Data(rest[slash...])
        }
    }
}

/// One control client shared by all views of a session. It never writes to
/// the shell or participates in choosing the size of its windows.
final class TmuxTurnObserver: Sendable {
    private let input = Pipe()
    private let pending: OSAllocatedUnfairLock<Process?>

    init(tmux: String, server: String, name: String,
         receive: @escaping @MainActor (TmuxTurnObserver, Int, Int, String) -> Void) {
        let process = Process(), output = Pipe()
        // The terminal beside this one is forked with every descriptor left
        // open, and the first starts the tmux server itself: with the write
        // end in that server, closing ours never ended this client, and the
        // session it was attached to outlived its tab for good.
        for end in [input, output].flatMap({ [$0.fileHandleForReading, $0.fileHandleForWriting] }) {
            _ = fcntl(end.fileDescriptor, F_SETFD, FD_CLOEXEC)
        }
        process.executableURL = URL(fileURLWithPath: tmux)
        // A read-only client can also block unrelated tmux send-keys calls.
        // The private input pipe stays empty until it closes on detach.
        process.arguments = ["-L", server, "-C", "attach-session", "-E", "-f", "ignore-size", "-t", "=" + name + ":"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        pending = OSAllocatedUnfairLock(initialState: process)
        let stream = OSAllocatedUnfairLock(initialState: TmuxTurnStream())
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let self else { handle.readabilityHandler = nil; return }
            stream.withLock { parser in
                parser.feed(data) { pane, code, payload in
                    DispatchQueue.main.async { [weak self] in
                        if let self { receive(self, pane, code, payload) }
                    }
                }
            }
        }
    }

    // The first view to receive output attaches, even while the UI is busy.
    func attach() {
        pending.withLock { process in
            guard let client = process else { return }
            process = nil
            DispatchQueue.global(qos: .userInitiated).async { try? client.run() }
        }
    }

    deinit { try? input.fileHandleForWriting.close() }
}
