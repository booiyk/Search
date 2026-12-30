import AppKit
import SwiftUI

/// An agent alive in one of x's terminals, as tmux lists it: with a tab, or
/// left at work when its tab was closed.
struct LiveAgent: Identifiable, Equatable {
    /// Its tmux session.
    let name: String
    /// Nil where the command isn't one x knows by name.
    let agent: CanvasAgent?
    let folder: String
    var id: String { name }

    /// "Codex · project"
    static func title(_ kind: CanvasAgent?, folder: String) -> String {
        let folder = (folder as NSString).lastPathComponent
        return (kind?.title ?? AppLocalization.text("Agent")) + (folder.isEmpty ? "" : " · " + folder)
    }

    /// Where tmux has it, and when that last showed something.
    struct Pane: Equatable {
        let agent: LiveAgent
        let id: Int
        let moved: TimeInterval
    }

    static let format = "#{session_name}|#{@search-agent-state}|#{pane_id}|#{window_activity}|#{pane_current_command}|#{pane_current_path}"

    /// One started here says so in its session's option; one typed at the
    /// prompt is known by the command in front, or by what it said of itself
    /// (`heard`), whatever its command is called.
    static func parse(_ text: String, heard: (String) -> Bool = { _ in false }) -> [Pane] {
        var found: [Pane] = []
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: "|", maxSplits: 5, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 6, let pane = Int(fields[2].dropFirst()),
                  !found.contains(where: { $0.agent.name == fields[0] }) else { continue }
            let agent = CanvasAgent(rawValue: fields[4]).flatMap { $0 == .custom ? nil : $0 }
            guard agent != nil || fields[1] == "running" || heard(fields[0]) else { continue }
            found.append(Pane(agent: LiveAgent(name: fields[0], agent: agent, folder: fields[5]), id: pane, moved: TimeInterval(fields[3]) ?? 0))
        }
        return found
    }
}

/// Which agents are alive and which wait for you. What each is doing comes
/// from the agent itself, as it says it; tmux is only asked for the list, at
/// launch and while the page that shows it is on screen.
@MainActor
final class AgentWatch: ObservableObject {
    static let shared = AgentWatch()

    @Published private(set) var agents: [LiveAgent] = []
    /// Sessions, the longest wait first. The number on the Dock icon.
    @Published private(set) var waiting: [String] = []
    private var due = false
    private var said: [String: String] = [:]

    /// Agents left at work by an earlier run of x are heard again.
    func start() {
        guard !Store.testing else { return }
        // Drawn again as their windows come up: only after that does a pane
        // that moves mean an agent at work.
        for (wait, settled) in [(1.5, false), (7.0, true)] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { Task { await self.refresh(recalling: true, settled: settled) } }
        }
    }

    /// Something was heard, opened or closed. Once a turn, however much was.
    func changed() {
        guard !due else { return }
        due = true
        DispatchQueue.main.async { [self] in
            due = false
            let now = TerminalSession.waiting, said = TerminalSession.said
            defer { self.said = said }
            guard now != waiting else {
                if said != self.said { objectWillChange.send() }
                return
            }
            waiting = now
            NSApp?.dockTile.badgeLabel = now.isEmpty ? nil : String(now.count)
        }
    }

    func refresh(recalling: Bool = false, settled: Bool = false) async {
        guard let text = await Self.panes() else { return }
        let hidden = TerminalSession.privateNames
        let panes = LiveAgent.parse(text, heard: { TerminalSession.activity(of: $0) != nil })
            .filter { !hidden.contains($0.agent.name) && !TerminalSession.isDiscarded($0.agent.name) }
        let now = panes.map(\.agent)
        TerminalSession.follow(Set(now.map(\.name).filter { TerminalSession.open($0) == nil }))
        if recalling {
            for pane in panes {
                TerminalSession.recall(pane.agent.name, pane: pane.id, moving: settled ? Date().timeIntervalSince1970 - pane.moved <= 2 : nil)
            }
        }
        if now != agents { agents = now }
    }

    /// The agents whose tabs were closed and that went on without one.
    var withoutTab: [LiveAgent] { agents.filter { TerminalSession.open($0.name) == nil } }

    func askToStopWithoutTab() {
        let going = withoutTab
        guard !going.isEmpty else { return }
        let busy = going.filter { [.working, .waiting].contains(TerminalSession.activity(of: $0.name)) }.count
        let ends = AppLocalization.text("They end where they are, and their terminals with them. The files they changed stay as they are.")
        Ask.sure(AppLocalization.format("Stop %@ agents whose tabs are closed?", going.count),
                 detail: busy == 0 ? ends : AppLocalization.format("%@ of them at work or waiting for you.", busy) + " " + ends,
                 confirm: AppLocalization.text("Stop")) { for agent in going { self.stop(agent.name) } }
    }

    func stop(_ name: String) {
        for browser in Browsers.all { browser.forgetClosedTerminal(name) }
        TerminalSession.stop(name)
        agents.removeAll { $0.name == name }
    }

    func askToStop(_ name: String, title: String) {
        Ask.sure(AppLocalization.format("Stop %@?", title),
                 detail: AppLocalization.text("It ends where it is, and its terminal with it. The files it changed stay as they are."),
                 confirm: AppLocalization.text("Stop")) { self.stop(name) }
    }

    /// Every pane on x's own tmux server. Empty with no server, nil with no tmux.
    private static func panes() async -> String? {
        guard let tmux = TerminalSession.tmuxPath else { return nil }
        return await withCheckedContinuation { reply in
            DispatchQueue.global(qos: .utility).async {
                let process = Process(), output = Pipe()
                process.executableURL = URL(fileURLWithPath: tmux)
                process.arguments = ["-u", "-L", TerminalSession.tmuxServer, "list-panes", "-a", "-F", LiveAgent.format]
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                guard (try? process.run()) != nil else { return reply.resume(returning: nil) }
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                reply.resume(returning: String(decoding: data, as: UTF8.self))
            }
        }
    }
}

extension AgentActivity {
    var colour: Color {
        switch self {
        case .working: return .green
        case .waiting: return .orange
        case .done, .ready: return .blue
        case .error: return .red
        }
    }
}

extension Tab {
    /// What the icon says of the terminal's agent: at work, waiting or
    /// failed as long as it is; done only until you have looked.
    var agentSign: AgentActivity? {
        guard let terminal else { return nil }
        if terminal.isRunning, let now = terminal.activity, now == .working || now == .waiting || now == .error { return now }
        switch agentNews {
        case .error: return .error
        case .done, .exited: return .done
        case .waiting, nil: return nil
        }
    }

    var agentWaitsUnseen: Bool { agentNews == .waiting && agentSign == .waiting }
}

extension Browser {
    /// A terminal's tab closed with an agent alive in it, which goes on:
    /// said once for all closed together, with the way to stop them.
    func leftRunning(_ terminal: TerminalSession) {
        guard terminal.agentAlive else { return }
        if leftAgents.isEmpty {
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.leftAgents.isEmpty else { return }
                let left = self.leftAgents
                self.leftAgents = []
                self.announce(left.count == 1 ? AppLocalization.format("%@ keeps running", left[0].title)
                                              : AppLocalization.format("%@ agents keep running", left.count),
                              symbol: left.count == 1 ? left[0].symbol : "person.2", seconds: 7, agents: left.map(\.name))
            }
        }
        leftAgents.append((terminal.name, LiveAgent.title(terminal.liveAgent, folder: terminal.folder), terminal.liveAgent?.symbol ?? "terminal"))
    }

    func stopAnnouncedAgents() {
        let names = announcedAgents
        guard !names.isEmpty else { return }
        for name in names {
            // Its own window's list may not be among Browsers.all (a test's).
            forgetClosedTerminal(name)
            AgentWatch.shared.stop(name)
        }
        announce(names.count == 1 ? AppLocalization.text("Agent stopped") : AppLocalization.format("%@ agents stopped", names.count))
    }

    /// The window is in front: what is on screen in it has been looked at.
    func agentsSeen() {
        for tab in tabs where tab.agentNews != nil && (tab.id == activeID || activeSplit?.contains(tab.id) == true) { tab.agentNews = nil }
    }

    /// The agent that has waited longest, or the one after the one in front.
    func showNextWaitingAgent() {
        let waiting = TerminalSession.waiting
        guard let first = waiting.first else {
            announce(AppLocalization.text("No agent is waiting for you"))
            return
        }
        let here = active?.terminal.flatMap { waiting.firstIndex(of: $0.name) }
        showAgent(here.map { waiting[($0 + 1) % waiting.count] } ?? first)
    }

    /// Its tab, in whichever window and space; the closed one back; or a new
    /// tab on its session.
    func showAgent(_ name: String) {
        let browsers = [self] + Browsers.all.filter { $0 !== self && !$0.isPopup }
        for browser in browsers {
            guard let tab = (browser.tabs + browser.parkedTabs).first(where: { $0.terminal?.name == name }) else { continue }
            if SiteNotifications.select(tab, in: browser), browser !== self { Browsers.show(browser) }
            return
        }
        for browser in browsers {
            guard var ghost = browser.ghosts.last(where: { $0.url.scheme == "x-terminal" && $0.url.host == name }) else { continue }
            // Alone, not with everything it was closed with.
            ghost.batch = nil
            browser.reopen(ghost)
            if browser !== self { Browsers.show(browser) }
            return
        }
        guard !privateWindow else { return Browsers.regularWindow(profile: profileID, foreground: true).showAgent(name) }
        let tab = newTab()
        // From a private tab the new one is private too, and would end it.
        guard !tab.shy else { return }
        tab.openTerminal(session: name)
        editing = false
    }
}

/// Window › Terminal Agents: each agent, what it is doing, and the way to it.
struct AgentsPanel: View {
    let browser: Browser
    @ObservedObject private var watch = AgentWatch.shared

    /// Those waiting for you first, then by folder.
    private var listed: [LiveAgent] {
        watch.agents.sorted { a, b in
            let one = watch.waiting.firstIndex(of: a.name) ?? .max, other = watch.waiting.firstIndex(of: b.name) ?? .max
            return one == other ? a.folder.localizedStandardCompare(b.folder) == .orderedAscending : one < other
        }
    }

    var body: some View {
        let listed = self.listed
        Plate(AppLocalization.text("Terminal Agents"), width: 600, close: { browser.putAway(.agents) }) {
            if listed.isEmpty {
                Card { Nothing("No agent is running in a terminal.") }
            } else {
                ScrollView {
                    Card {
                        VStack(spacing: 0) {
                            ForEach(listed) { agent in
                                if agent != listed.first { Rule() }
                                Row(agent: agent, go: { browser.showAgent(agent.name) },
                                    stop: { watch.askToStop(agent.name, title: Row.title(agent)) })
                            }
                        }
                    }
                    .padding(.bottom, 2)
                }
                .listHeight(420)
            }
        } foot: {
            HStack {
                Text(AppLocalization.format("%@ waiting for you", watch.waiting.count))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                Spacer()
                let left = watch.withoutTab.count
                if left > 0 {
                    Pill(AppLocalization.format("Stop %@ With Closed Tabs", left)) { watch.askToStopWithoutTab() }
                }
                if !watch.waiting.isEmpty {
                    Pill(AppLocalization.text("Next")) { browser.showNextWaitingAgent() }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                if NSApp.isActive || watch.agents.isEmpty { await watch.refresh() }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
    }

    private struct Row: View {
        let agent: LiveAgent
        let go: () -> Void
        let stop: () -> Void
        @State private var hovering = false

        static func title(_ agent: LiveAgent) -> String {
            let kind = agent.agent ?? TerminalSession.agent(of: agent.name) ?? TerminalRecords[agent.name]?.agent
            return LiveAgent.title(kind, folder: agent.folder)
        }

        private var activity: AgentActivity? { TerminalSession.activity(of: agent.name) }
        private var status: String {
            let doing = activity?.title ?? AppLocalization.text("Active")
            return TerminalSession.open(agent.name) == nil ? doing + " · " + AppLocalization.text("its tab is closed") : doing
        }

        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: activity == .waiting ? "questionmark.circle.fill" : "circle.fill")
                    .font(.system(size: activity == .waiting ? 14 : 8))
                    .foregroundStyle(activity?.colour ?? .gray)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.title(agent))
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.ink)
                    Text((agent.folder as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .truncationMode(.head)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if hovering {
                    Quick("Stop", tint: .red.opacity(0.75), act: stop)
                } else {
                    Text(status)
                        .font(.system(size: 11.5))
                        .foregroundStyle(activity == .waiting ? AnyShapeStyle(Color.asking) : AnyShapeStyle(Palette.muted))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(hovering ? Palette.hover : .clear)
            .contentShape(Rectangle())
            .onTapGesture(perform: go)
            .onHover { hovering = $0 }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: Text(AppLocalization.text("Open terminal")), go)
            .accessibilityAction(named: Text(AppLocalization.text("Stop")), stop)
            .help(AppLocalization.text("Open its terminal"))
        }
    }
}
