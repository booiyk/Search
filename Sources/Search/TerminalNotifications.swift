import Foundation
import os
import SwiftTerm

/// A turn can finish many times before the command returns to the shell.
struct TerminalNotice: Equatable {
    enum Event { case done, error, exited, waiting }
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
        case .waiting: return AppLocalization.text("Waiting for your answer.")
        }
    }
}

/// What an agent is doing, as it says itself. Nil where it hasn't said yet.
enum AgentActivity: String, Codable {
    /// At its prompt, nothing asked of it.
    case ready
    case working
    /// Stopped until you answer: a permission, a question, a sign-in.
    case waiting
    case done, error

    /// A Return typed for you is read as a new task, never as a yes to a
    /// question that is up.
    var takesTask: Bool { self != .waiting }

    var title: String {
        switch self {
        case .ready: return AppLocalization.text("Ready")
        case .working: return AppLocalization.text("At work")
        case .waiting: return AppLocalization.text("Waiting for you")
        case .done: return AppLocalization.text("Done")
        case .error: return AppLocalization.text("Failed")
        }
    }

    var state: TerminalProgramStatusState {
        switch self {
        case .ready: return .idle
        case .working: return .working
        case .waiting: return .blocked
        case .done: return .done
        case .error: return .error
        }
    }

    init(_ state: TerminalProgramStatusState) {
        switch state {
        case .idle: self = .ready
        case .working: self = .working
        case .blocked: self = .waiting
        case .done: self = .done
        case .error: self = .error
        }
    }
}

/// Only the root record describes the user's turn. OpenCode also publishes
/// per-session records and repeats its root record during a single response.
struct TerminalTurns {
    private var states: [CanvasAgent: TerminalProgramStatusState] = [:]
    private var reported = false
    private var awaitingClaudeHook = false
    /// What the pane's agent last said of itself.
    private(set) var activity: AgentActivity?
    /// Which one said it: launched from the canvas or typed at the prompt.
    private(set) var agent: CanvasAgent?
    /// Claude's own name for its conversation, to come back to it by.
    private(set) var conversation: String?

    init() {}

    /// As it was when x was last open (TerminalRecord).
    init(recalling record: TerminalRecord) {
        activity = record.activity
        agent = record.agent
        conversation = record.conversation
        if let agent, let activity { states[agent] = activity.state }
    }

    /// Claude says nothing when you answer its question, only once the tool
    /// has run: the key that answers is the sign it went back to work.
    mutating func answered() {
        guard states[.claude] == .blocked else { return }
        states[.claude] = .working
        activity = .working
    }

    /// Claude's hooks (Resources/search-terminal).
    private mutating func claude(_ word: Substring) -> TerminalNotice? {
        agent = .claude
        switch word {
        case "ready":
            // Escape, or a conversation just opened: nothing to tell.
            awaitingClaudeHook = false
            states[.claude] = .idle
        case "working":
            awaitingClaudeHook = false
            states[.claude] = .working
        case "resumed":
            // After every tool; only one that had been asked about counts.
            guard states[.claude] == .blocked else { return nil }
            states[.claude] = .working
        case "waiting":
            guard states.updateValue(.blocked, forKey: .claude) != .blocked else { return nil }
            activity = .waiting
            return TerminalNotice(agent: .claude, event: .waiting)
        default: return nil
        }
        activity = states[.claude].map(AgentActivity.init)
        return nil
    }

    mutating func receive(_ payload: String, code: Int, launch: CanvasAgent?, onExit: () -> Void = {}) -> TerminalNotice? {
        if code == 777 {
            if payload == "search-claude-stop" || payload == "search-claude-error" {
                // Claude can also send native status for this same turn, in either order.
                if awaitingClaudeHook { awaitingClaudeHook = false; return nil }
                let failed = payload == "search-claude-error"
                states[.claude] = failed ? .error : .done
                activity = failed ? .error : .done
                agent = .claude
                reported = true
                return TerminalNotice(agent: .claude, event: failed ? .error : .done)
            }
            if payload.hasPrefix("search-claude-") {
                let words = payload.dropFirst("search-claude-".count).split(separator: ":", maxSplits: 1)
                if words.count == 2, UUID(uuidString: String(words[1])) != nil { conversation = String(words[1]) }
                return words.first.flatMap { claude($0) }
            }
            guard payload == "search-agent-finished" || payload == "search-agent-failed" else { return nil }
            activity = nil
            agent = nil
            states.removeAll()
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
        if state == "clear" { states.removeAll(); activity = nil; agent = nil; awaitingClaudeHook = false; return nil }
        guard let app, let agent = CanvasAgent(rawValue: app == "claude-code" ? "claude" : app),
              let next = TerminalProgramStatusState(rawValue: state) else { return nil }
        let previous = states.updateValue(next, forKey: agent)
        activity = AgentActivity(next)
        self.agent = agent
        guard previous != next else { return nil }
        if agent == .claude { awaitingClaudeHook = next == .done || next == .error }
        switch next {
        case .done, .error: break
        case .blocked: return TerminalNotice(agent: agent, event: .waiting)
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
    private static let subscribed = Data("%subscription-changed search ".utf8)
    private static let prefix = Data(#"\033]"#.utf8)
    // tmux passthrough doubles ESC in the string terminator.
    private static let endings = [Data(#"\007"#.utf8), Data(#"\033\134"#.utf8), Data(#"\033\033\134"#.utf8)]

    /// `status`: the value of the "search" subscription, each time it changes.
    mutating func feed(_ data: Data, status: (String) -> Void = { _ in }, receive: (Int, Int, String) -> Void) {
        line.append(data)
        while let end = line.firstIndex(of: 10) {
            let row = line[..<end]
            line.removeSubrange(...end)
            if row.starts(with: Self.subscribed) {
                if let colon = row.range(of: Data(" : ".utf8)) { status(String(decoding: row[colon.upperBound...], as: UTF8.self)) }
                continue
            }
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

/// What the panes of a session said so far, kept as long as its observer:
/// the state belongs to the pane, even if the tab that launched it closes.
@MainActor
final class TerminalTurnLog {
    var panes: [Int: TerminalTurns] = [:]
    /// The pane that spoke last: the one whose question a key answers.
    private(set) var last: Int?
    var activity: AgentActivity? { last.flatMap { panes[$0]?.activity } }
    var agent: CanvasAgent? { last.flatMap { panes[$0]?.agent } }
    /// When it began what it is doing now: the longest wait is answered first.
    private(set) var since = Date()
    private var was: AgentActivity?
    /// The subscription's last line, for a tab that joins later.
    var status: String?
    nonisolated init() {}

    func spoke(_ pane: Int) {
        last = pane
        guard activity != was else { return }
        was = activity
        since = Date()
    }

    /// Only where nothing has been heard since.
    func recall(_ record: TerminalRecord, pane: Int) {
        guard last == nil else { return }
        panes[pane] = TerminalTurns(recalling: record)
        spoke(pane)
    }

    /// The agent is gone, and what it said last with it.
    func forget() {
        panes.removeAll()
        last = nil
        was = nil
    }
}

/// One control client shared by all views of a session. It never writes to
/// the shell or participates in choosing the size of its windows. The one
/// line it says is a subscription: tmux tells it, at most once a second and
/// only on a change, whether the agent still runs, what runs in front and which
/// folder the shell stands in, so nothing here has to ask.
final class TmuxTurnObserver: Sendable {
    let log = TerminalTurnLog()
    private let input = Pipe()
    private let pending: OSAllocatedUnfairLock<Process?>

    init(tmux: String, server: String, name: String,
         status: @escaping @MainActor (TmuxTurnObserver, String) -> Void,
         ended: @escaping @MainActor (TmuxTurnObserver) -> Void,
         receive: @escaping @MainActor (TmuxTurnObserver, Int, Int, String) -> Void) {
        let process = Process(), output = Pipe()
        // The terminal beside this one is forked with every descriptor left
        // open, and the first starts the tmux server itself: with the write
        // end in that server, closing ours never ended this client, and the
        // session it was attached to outlived its tab for good.
        for end in [input, output].flatMap({ [$0.fileHandleForReading, $0.fileHandleForWriting] }) {
            _ = fcntl(end.fileDescriptor, F_SETFD, FD_CLOEXEC)
        }
        // Its session may be gone by the time the line below is written.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.executableURL = URL(fileURLWithPath: tmux)
        // A read-only client can also block unrelated tmux send-keys calls.
        // The private input pipe carries the subscription and closes on detach.
        // -u: the folder's name as it is, whatever the app's locale.
        process.arguments = ["-u", "-L", server, "-C", "attach-session", "-E", "-f", "ignore-size", "-t", "=" + name + ":"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        pending = OSAllocatedUnfairLock(initialState: process)
        let stream = OSAllocatedUnfairLock(initialState: TmuxTurnStream())
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let self else {
                handle.readabilityHandler = nil
                DispatchQueue.main.async { [weak self] in
                    if let self { ended(self) }
                }
                return
            }
            stream.withLock { parser in
                parser.feed(data, status: { value in
                    DispatchQueue.main.async { [weak self] in
                        if let self { status(self, value) }
                    }
                }) { pane, code, payload in
                    DispatchQueue.main.async { [weak self] in
                        if let self { receive(self, pane, code, payload) }
                    }
                }
            }
        }
    }

    private static let subscribe = "refresh-client -B 'search::#{@search-agent-state}|#{pane_current_command}|#{pane_current_path}'\n"

    // The first view to receive output attaches, even while the UI is busy.
    func attach() {
        pending.withLock { process in
            guard let client = process else { return }
            process = nil
            let input = input
            DispatchQueue.global(qos: .userInitiated).async {
                guard (try? client.run()) != nil else { return }
                try? input.fileHandleForWriting.write(contentsOf: Data(Self.subscribe.utf8))
            }
        }
    }

    deinit { try? input.fileHandleForWriting.close() }
}
