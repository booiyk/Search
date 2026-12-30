import AppKit
import SwiftTerm
import SwiftUI

/// x: satu sesi terminal yang hidup di dalam sebuah Tab.
/// Shell berjalan di dalam sesi tmux bernama (server tmux "agebrowser", nama
/// lama yang dipertahankan: sesi yang masih hidup tinggal di server itu, dan
/// mengganti namanya akan meninggalkan mereka), jadi ia tetap hidup walau
/// aplikasi ditutup; membuka sesi dengan nama yang sama menyambung ke shell
/// yang sama. Tanpa tmux, jatuh ke zsh biasa.
@MainActor
final class TerminalSession: NSObject, ObservableObject, LocalProcessTerminalViewDelegate {
    let view: LocalProcessTerminalView
    /// Nama sesi tmux. Sama setelah aplikasi dibuka lagi.
    let name: String

    @Published private(set) var title = ""
    @Published private(set) var isRunning = true
    @Published private(set) var agentRunning: Bool?
    /// What the agent says it is doing; nil until it has said, or for a shell.
    @Published private(set) var activity: AgentActivity?
    private(set) var agent: CanvasAgent?
    private(set) var agentDirectory: String?
    /// Where the shell stands now.
    private(set) var directory: String?
    private let remembers: Bool
    private var plainTurns: TerminalTurnLog?
    var onNotice: ((TerminalNotice) -> Void)?
    private var agentEvents: TerminalOscObservation?
    private var tmuxEvents: TmuxTurnObserver?
    private var released = false
    /// What the view wears now (TerminalStyle.swift); nil as SwiftTerm made it.
    var style: TerminalStyle?
    private static let live = NSHashTable<TerminalSession>.weakObjects()

    nonisolated static let tmuxPath: String? = [
        "/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux",
    ].first { FileManager.default.isExecutableFile(atPath: $0) }
    nonisolated static let tmuxServer = Store.world.map { "agebrowser-\($0)" } ?? "agebrowser"

    // Claude's status query may not reach the terminal through tmux. The bundled
    // hooks apply to manual launches too, without editing the user's settings.
    private static let claudePlugin = bundled("search-terminal", holding: "hooks/hooks.json")

    /// A folder of the app's Resources, or of the checkout's in a debug build.
    nonisolated static func bundled(_ name: String, holding file: String) -> String? {
        var folder = Bundle.main.url(forResource: name, withExtension: nil)
        #if DEBUG
        if folder == nil {
            folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Resources/" + name)
        }
        #endif
        guard let folder, FileManager.default.isReadableFile(atPath: folder.appendingPathComponent(file).path)
        else { return nil }
        return folder.path
    }

    private static var agentEnvironment: [String] {
        let plugins = [claudePlugin, AgentBrowserTools.claudePlugin].compactMap { $0 }
        return plugins.isEmpty ? [] : ["CLAUDE_CODE_PLUGIN_DIRS=" + plugins.joined(separator: ":")]
    }

    /// `directory`: folder awal sesi (bawaan: home). `command`: dijalankan sekali di
    /// sesi yang baru dibuat, tidak diulang saat menyambung ke sesi tmux yang
    /// sudah ada. `title`: judul awal tab. `prompt`: the agent's first task.
    /// `remembers`: off for a private tab, whose folder is never written down.
    init(name: String? = nil, directory: String? = nil, command: String? = nil, title: String? = nil,
         prompt: String? = nil, remembers: Bool = true) {
        let fresh = name == nil
        let sessionName = name ?? "t-" + UUID().uuidString.prefix(8).lowercased()
        self.name = sessionName
        self.remembers = remembers
        view = SearchTerminalView(frame: NSRect(x: 0, y: 0, width: 820, height: 520))
        super.init()
        TerminalSession.live.add(self)
        if let title { self.title = title }
        view.processDelegate = self
        (view as? SearchTerminalView)?.typed = { [weak self] in self?.typed($0) }
        // Only used if tmux has no such session any more: a Mac restarted.
        let record = fresh || !remembers ? nil : TerminalRecords[sessionName]
        let kept = record.flatMap { FileManager.default.fileExists(atPath: $0.directory) ? $0.directory : nil }
        let start = directory ?? kept ?? NSHomeDirectory()
        let launch = fresh && command?.isEmpty == false ? command : nil
        let agent = CanvasAgent.allCases.first { $0.command == launch || $0.rawValue == launch }
        self.agent = agent
        agentRunning = launch == nil ? nil : true
        if launch != nil { agentDirectory = start }
        if fresh, remembers { TerminalRecords.keep(TerminalRecord(directory: start, agent: agent), for: sessionName) }
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        var shellArgs = ["-l"]
        if let launch {
            let line = agent?.line(prompt: prompt) ?? launch
            shellArgs += ["-i", "-c", Self.script(line, session: sessionName, shell: shell), shell, start]
        } else if kept != nil, let gone = record?.agent, let line = gone.line(resuming: record?.conversation) {
            shellArgs += ["-i", "-c", Self.script(line, session: sessionName, shell: shell, offering: gone), shell, start]
        }
        let environment = Self.agentEnvironment
        if let tmux = Self.tmuxPath {
            let target = "=" + sessionName + ":"
            var args = ["-L", Self.tmuxServer, "new-session", "-A", "-s", sessionName, "-c", start]
            for variable in environment { args += ["-e", variable] }
            if shellArgs.count > 1 { args += [shell] + shellArgs }
            if launch != nil { args += [";", "set-option", "-t", target, "@search-agent-state", "running"] }
            args += [";", "set-option", "-t", target, "status", "off",
                     ";", "set-option", "-t", target, "mouse", "on"]
            observeTmux(tmux, agent: agent)
            // First output means the interactive client has created the session.
            view.setProcessOutputHandler { [weak self, weak tmuxEvents] in
                tmuxEvents?.attach()
                DispatchQueue.main.async { self?.view.setProcessOutputHandler(nil) }
            }
            view.startProcess(executable: tmux, args: args, currentDirectory: start)
        } else {
            let turns = TerminalTurnLog()
            plainTurns = turns
            agentEvents = view.observeOscEvents(codes: [7501, 777]) { [weak self] event in
                let payload = String(decoding: event.payload, as: UTF8.self)
                DispatchQueue.main.async {
                    guard let self, self.isRunning else { return }
                    let notice = turns.panes[0, default: TerminalTurns()]
                        .receive(payload, code: event.code, launch: agent, onExit: { self.agentRunning = false })
                    turns.last = 0
                    self.heard(turns)
                    if let notice { self.onNotice?(notice) }
                }
            }
            view.startProcess(executable: shell, args: shellArgs,
                              environment: Terminal.getEnvironmentVariables() + environment, currentDirectory: start)
        }
        // A session rejoined by name learns its folder (and agent state) from
        // tmux, so its notices can name the folder like the tab that started it.
        if !fresh { Task { await refreshAgentStatus() } }
    }

    /// The shell line an agent runs in: started after shell setup, without
    /// typing into a possibly busy terminal, and a shell once it ends.
    /// `offering`: asked first, for an agent whose session a restart ended.
    private static func script(_ launch: String, session: String, shell: String, offering: CanvasAgent? = nil) -> String {
        // Pass the path as data. A failed cd must never run the agent in Home.
        var waitForObserver = "", finish = "", start = ""
        if let tmux = tmuxPath {
            let client = [tmux, "-L", tmuxServer].map(shellQuote).joined(separator: " ")
            let target = shellQuote("=" + session + ":")
            // A fast agent can finish before the control client attaches. Don't block launch if it fails.
            waitForObserver = """
            for search_delay in 0.01 0.02 0.04 0.08 0.16 0.32 0.64; do
                [ -n "$(\(client) list-clients -t \(target) -f '#{client_control_mode}' -F 1 2>/dev/null)" ] && break
                /bin/sleep "$search_delay"
            done
            """
            finish = "\(client) set-option -t \(target) @search-agent-state finished"
            start = "\(client) set-option -t \(target) @search-agent-state running"
        }
        // Let zsh report an interrupted command (SIGINT, 130) before returning to the prompt.
        let run = """
        if cd -- "$1" && (
        \(waitForObserver)
        \(launch)
        ) || [ "$?" = 130 ]; then
            printf '\\033]777;search-agent-finished\\007'
        else
            printf '\\033]777;search-agent-failed\\007'
        fi
        \(finish)
        """
        let leave = "exec \(shellQuote(shell)) -l"
        guard let offering else { return ["trap ':' INT", run, leave].joined(separator: "\n") }
        let told = AppLocalization.format("%@ was open here before the Mac restarted.", offering.title)
        let asked = AppLocalization.text("Press Return to continue the conversation, or n and Return for a shell:")
        return """
        trap ':' INT
        cd -- "$1"
        printf '%s\\n%s ' \(shellQuote(told)) \(shellQuote(asked))
        if read -r search_answer && [ -z "$search_answer" ]; then
        \(start)
        \(run)
        fi
        \(leave)
        """
    }

    private func observeTmux(_ tmux: String, agent: CanvasAgent?) {
        if let existing = Self.live.allObjects.first(where: { $0.name == name && $0.tmuxEvents != nil }) {
            tmuxEvents = existing.tmuxEvents
            activity = existing.activity
            self.agent = existing.agent
            return
        }
        tmuxEvents = TmuxTurnObserver(tmux: tmux, server: Self.tmuxServer, name: name) { observer, value in
            for client in Self.clients(of: observer) { client.status(value) }
        } receive: { [weak self] observer, pane, code, payload in
            let clients = Self.clients(of: observer)
            let notice = observer.log.panes[pane, default: TerminalTurns()].receive(payload, code: code, launch: agent) {
                for client in clients { client.agentRunning = false }
            }
            observer.log.last = pane
            for client in clients { client.heard(observer.log) }
            if let notice {
                let owner = self?.tmuxEvents === observer ? self : nil
                (owner?.onNotice ?? clients.compactMap(\.onNotice).first)?(notice)
            }
        }
    }

    private static func clients(of observer: TmuxTurnObserver) -> [TerminalSession] {
        live.allObjects.filter { $0.tmuxEvents === observer && $0.isRunning }
    }

    /// The agent said something of itself.
    private func heard(_ log: TerminalTurnLog) {
        guard let turns = log.last.flatMap({ log.panes[$0] }) else { return }
        if activity != turns.activity { activity = turns.activity }
        if let speaking = turns.agent, agent != speaking { agent = speaking }
        guard remembers else { return }
        var record = TerminalRecords[name] ?? TerminalRecord(directory: directory ?? agentDirectory ?? NSHomeDirectory())
        record.agent = agentRunning == false ? nil : turns.agent ?? record.agent
        record.conversation = record.agent == .claude ? turns.conversation ?? record.conversation : nil
        TerminalRecords.keep(record, for: name)
    }

    /// The subscription's line: "running|/folder", "|/folder" for a shell.
    private func status(_ value: String) {
        let fields = value.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard fields.count == 2, fields[1].hasPrefix("/") else { return }
        let folder = String(fields[1])
        directory = folder
        if fields[0] == "running" || fields[0] == "finished" {
            agentDirectory = folder
            if agentRunning != (fields[0] == "running") { agentRunning = fields[0] == "running" }
        }
        guard remembers else { return }
        var record = TerminalRecords[name] ?? TerminalRecord(directory: folder)
        record.directory = folder
        if fields[0] == "finished", activity == nil { record.agent = nil; record.conversation = nil }
        TerminalRecords.keep(record, for: name)
    }

    /// A key that answers Claude's question (see TerminalTurns.answered).
    private func typed(_ bytes: ArraySlice<UInt8>) {
        guard activity == .waiting, agent == .claude, bytes.count == 1, let key = bytes.first,
              key == 13 || (49...57).contains(key), let log = tmuxEvents?.log ?? plainTurns, let pane = log.last else { return }
        log.panes[pane]?.answered()
        for client in tmuxEvents.map(Self.clients) ?? [self] { client.heard(log) }
    }

    /// A task for the agent at its prompt, sent as if you had typed it.
    /// False, and nothing sent, unless the agent has said it isn't asking
    /// you something: Return there would say yes for you.
    func give(task: String) -> Bool {
        guard isRunning, agentRunning != false, activity?.takesTask == true, pasteWebText(task) else { return false }
        // The paste first, whole: some agents take a Return in the same
        // breath for a line of it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.isRunning, self.activity?.takesTask == true else { return }
            self.view.send(txt: "\r")
        }
        return true
    }

    private func stopObserving() {
        view.setProcessOutputHandler(nil)
        agentEvents = nil
        tmuxEvents = nil
    }

    nonisolated static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }

    /// Read the selected pane even when the tab is closed and its client detached.
    static func agentStatus(_ name: String) async -> (running: Bool, directory: String)? {
        guard let tmux = tmuxPath else { return nil }
        let result: String? = await withCheckedContinuation { reply in
            DispatchQueue.global(qos: .utility).async {
                let process = Process(), output = Pipe()
                process.executableURL = URL(fileURLWithPath: tmux)
                // -u: an app opened from the Dock has no locale, and tmux then
                // answers with every line break and accent as "_".
                process.arguments = ["-u", "-L", Self.tmuxServer, "display-message", "-p", "-t", "=" + name + ":",
                                     "#{@search-agent-state}\n#{pane_current_path}"]
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                    let data = output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    reply.resume(returning: process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil)
                } catch { reply.resume(returning: nil) }
            }
        }
        guard let result, result.hasSuffix("\n") else { return nil }
        let fields = result.dropLast().split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard fields.count == 2, fields[0] == "running" || fields[0] == "finished" else { return nil }
        return (fields[0] == "running", String(fields[1]))
    }

    func refreshAgentStatus() async {
        guard isRunning, let state = await Self.agentStatus(name), isRunning else { return }
        agentDirectory = state.directory
        if agentRunning != state.running { agentRunning = state.running }
    }

    @discardableResult
    func pasteWebText(_ text: String) -> Bool {
        guard isRunning else { return false }
        let bracketed = view.terminalInputStateSnapshot()?.bracketedPasteMode == true
        let clean = Self.webPaste(text, bracketed: bracketed)
        guard !clean.isEmpty else { return false }
        view.pasteText(clean)
        return true
    }

    static func webPaste(_ text: String, bracketed: Bool) -> String {
        let text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return String(text.unicodeScalars.map { scalar -> Character in
            if scalar == "\n" { return bracketed ? "\n" : " " }
            if CharacterSet.controlCharacters.contains(scalar) { return " " }
            return Character(scalar)
        })
    }

    /// Sesi hanya ditinggalkan hidup jika masih disimpan untuk pemulihan.
    func terminate(preservingSession: Bool = false) {
        released = true
        stopObserving()
        if isRunning {
            isRunning = false
            agentRunning = false
            view.process.terminate()
        }
        if !preservingSession { TerminalSession.discardSessions([name]) }
    }

    /// Jangan hentikan shell yang masih dimiliki tab atau catatan pemulihan lain.
    static func discardSessions(_ names: Set<String>, keeping: Set<String> = []) {
        let used = Set(live.allObjects.filter { !$0.released }.map(\.name)).union(keeping)
        let gone = names.subtracting(used)
        for name in gone { killSession(name) }
        TerminalRecords.forget(gone)
    }

    nonisolated static func killSession(_ name: String) {
        guard let tmux = tmuxPath, !name.isEmpty, !name.contains(":") else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmux)
        // Destroy now if detached, or after the last client (including outside x) leaves.
        process.arguments = ["-L", tmuxServer, "set-option", "-t", "=" + name + ":", "destroy-unattached", "on"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    // MARK: LocalProcessTerminalViewDelegate
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) { self.title = title }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        stopObserving()
        isRunning = false
        agentRunning = false
        title = AppLocalization.text("Terminal (done)")
    }
    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        stopObserving()
        isRunning = false
        agentRunning = false
        title = AppLocalization.text("Terminal (failed to start)")
    }
}

/// Menempelkan view terminal sebuah sesi ke tampilan SwiftUI (dipakai Stage).
struct TerminalTabView: NSViewRepresentable {
    let session: TerminalSession
    @ObservedObject var browser: Browser
    let tab: Tab.ID
    var style = TerminalStyle()

    private var wantsFocus: Bool {
        browser.activeID == tab && !browser.fieldShowing && browser.editingTab == nil
            && !browser.finding && !browser.peekInFront
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        session.wear(style)
        return session.view
    }

    func updateNSView(_ view: LocalProcessTerminalView, context: Context) {
        session.wear(style)
        let coordinator = context.coordinator
        let wanted = wantsFocus
        let requested = wanted && !coordinator.wanted
        coordinator.wanted = wanted
        guard requested else { return }
        // Split panes stay mounted: selecting one again only updates it.
        // A redraw alone must leave another control's keyboard focus alone.
        DispatchQueue.main.async { [weak view, weak coordinator] in
            guard coordinator?.wanted == true, wantsFocus, let view,
                  let window = view.window, !view.isHiddenOrHasHiddenAncestor else { return }
            if let responder = window.firstResponder as? NSView,
               responder === view || responder.isDescendant(of: view) { return }
            window.makeFirstResponder(view)
        }
    }

    static func dismantleNSView(_ view: LocalProcessTerminalView, coordinator: Coordinator) {
        coordinator.wanted = false
    }

    final class Coordinator {
        var wanted = false
    }
}
