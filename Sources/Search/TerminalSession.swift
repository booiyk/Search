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
    private(set) var agentDirectory: String?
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
    private static let claudePlugin: String? = {
        var folder = Bundle.main.url(forResource: "search-terminal", withExtension: nil)
        #if DEBUG
        if folder == nil {
            folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Resources/search-terminal")
        }
        #endif
        guard let folder, FileManager.default.isReadableFile(atPath: folder.appendingPathComponent("hooks/hooks.json").path)
        else { return nil }
        return "CLAUDE_CODE_PLUGIN_DIRS=" + folder.path
    }()

    /// `directory`: folder awal sesi (bawaan: home). `command`: dijalankan sekali di
    /// sesi yang baru dibuat, tidak diulang saat menyambung ke sesi tmux yang
    /// sudah ada. `title`: judul awal tab.
    init(name: String? = nil, directory: String? = nil, command: String? = nil, title: String? = nil) {
        let fresh = name == nil
        let sessionName = name ?? "t-" + UUID().uuidString.prefix(8).lowercased()
        self.name = sessionName
        view = SearchTerminalView(frame: NSRect(x: 0, y: 0, width: 820, height: 520))
        super.init()
        TerminalSession.live.add(self)
        if let title { self.title = title }
        view.processDelegate = self
        let start = directory ?? NSHomeDirectory()
        let launch = fresh && command?.isEmpty == false ? command : nil
        let agent = CanvasAgent.allCases.first { $0.command == launch || $0.rawValue == launch }
        agentRunning = launch == nil ? nil : true
        if launch != nil { agentDirectory = start }
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        var shellArgs = ["-l"]
        if let launch {
            // Start after shell setup, without typing into a possibly busy terminal.
            // Pass the path as data. A failed cd must never run the agent in Home.
            var waitForObserver = "", finish = ""
            if let tmux = Self.tmuxPath {
                let client = [tmux, "-L", Self.tmuxServer].map(Self.shellQuote).joined(separator: " ")
                let target = Self.shellQuote("=" + sessionName + ":")
                // A fast agent can finish before the control client attaches. Don't block launch if it fails.
                waitForObserver = """
                for search_delay in 0.01 0.02 0.04 0.08 0.16 0.32 0.64; do
                    [ -n "$(\(client) list-clients -t \(target) -f '#{client_control_mode}' -F 1 2>/dev/null)" ] && break
                    /bin/sleep "$search_delay"
                done
                """
                finish = "\(client) set-option -t \(target) @search-agent-state finished"
            }
            // Let zsh report an interrupted command (SIGINT, 130) before returning to the prompt.
            let script = """
            trap ':' INT
            if cd -- "$1" && (
            \(waitForObserver)
            \(launch)
            ) || [ "$?" = 130 ]; then
                printf '\\033]777;search-agent-finished\\007'
            else
                printf '\\033]777;search-agent-failed\\007'
            fi
            \(finish)
            exec \(Self.shellQuote(shell)) -l
            """
            shellArgs += ["-i", "-c", script, shell, start]
        }
        if let tmux = Self.tmuxPath {
            let target = "=" + sessionName + ":"
            var args = ["-L", Self.tmuxServer, "new-session", "-A", "-s", sessionName, "-c", start]
            if let plugin = Self.claudePlugin { args += ["-e", plugin] }
            if launch != nil {
                args += [shell] + shellArgs
                args += [";", "set-option", "-t", target, "@search-agent-state", "running"]
            }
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
            var environment = Terminal.getEnvironmentVariables()
            if let plugin = Self.claudePlugin { environment.append(plugin) }
            var turns = TerminalTurns()
            agentEvents = view.observeOscEvents(codes: [7501, 777]) { [weak self] event in
                let payload = String(decoding: event.payload, as: UTF8.self)
                DispatchQueue.main.async {
                    guard let self, self.isRunning else { return }
                    let notice = turns.receive(payload, code: event.code, launch: agent, onExit: { self.agentRunning = false })
                    if let notice { self.onNotice?(notice) }
                }
            }
            view.startProcess(executable: shell, args: shellArgs, environment: environment, currentDirectory: start)
        }
        // A session rejoined by name learns its folder (and agent state) from
        // tmux, so its notices can name the folder like the tab that started it.
        if !fresh { Task { await refreshAgentStatus() } }
    }

    private func observeTmux(_ tmux: String, agent: CanvasAgent?) {
        if let existing = Self.live.allObjects.first(where: { $0.name == name && $0.tmuxEvents != nil }) {
            tmuxEvents = existing.tmuxEvents
            return
        }
        // State belongs to the pane, even if the tab that launched it closes.
        var turns: [Int: TerminalTurns] = [:]
        tmuxEvents = TmuxTurnObserver(tmux: tmux, server: Self.tmuxServer, name: name) { [weak self] observer, pane, code, payload in
            let clients = Self.live.allObjects.filter { $0.tmuxEvents === observer && $0.isRunning }
            let notice = turns[pane, default: TerminalTurns()].receive(payload, code: code, launch: agent) {
                for client in clients { client.agentRunning = false }
            }
            if let notice {
                let owner = self?.tmuxEvents === observer ? self : nil
                (owner?.onNotice ?? clients.compactMap(\.onNotice).first)?(notice)
            }
        }
    }

    private func stopObserving() {
        view.setProcessOutputHandler(nil)
        agentEvents = nil
        tmuxEvents = nil
    }

    nonisolated private static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }

    /// Read the selected pane even when the tab is closed and its client detached.
    static func agentStatus(_ name: String) async -> (running: Bool, directory: String)? {
        guard let tmux = tmuxPath else { return nil }
        let result: String? = await withCheckedContinuation { reply in
            DispatchQueue.global(qos: .utility).async {
                let process = Process(), output = Pipe()
                process.executableURL = URL(fileURLWithPath: tmux)
                process.arguments = ["-L", Self.tmuxServer, "display-message", "-p", "-t", "=" + name + ":",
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
        agentRunning = state.running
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
        for name in names.subtracting(used) { killSession(name) }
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
