import SwiftUI

// The sidebar's side of the agents: a canvas and its terminals as one block
// that folds, and what they are all doing at the foot of the column.

/// The ground a canvas shares with the terminals under it, a piece behind
/// each row and over the gap to the next, and the line that joins them.
struct CanvasBlock: View {
    enum Place { case head, middle, last }
    let place: Place
    let fill: Color
    let gap: CGFloat

    var body: some View {
        let top: CGFloat = place == .head ? 10 : 0, foot: CGFloat = place == .last ? 10 : 0
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: foot, bottomTrailingRadius: foot,
                                   topTrailingRadius: top, style: .continuous)
                .fill(fill)
            if place != .head {
                // Down the middle of the canvas's own icon, as far as the
                // last one's.
                VStack(spacing: 0) {
                    Rectangle().fill(.primary.opacity(0.14)).frame(width: 1).frame(maxHeight: .infinity)
                    if place == .last { Color.clear.frame(width: 1).frame(maxHeight: .infinity) }
                }
                .padding(.leading, 17)
            }
        }
        .padding(.bottom, place == .last ? 0 : -gap)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The end of a canvas's row: how many agents under it wait for you, what
/// the others are doing while they are folded away, and the fold.
struct CanvasRowEnd: View {
    let browser: Browser
    let tab: Tab
    @ObservedObject var canvas: CanvasSession
    @ObservedObject private var watch = AgentWatch.shared
    @State private var hovering = false

    var body: some View {
        let doing = (browser.canvasTerminals()[tab.id] ?? []).map { $0.terminal?.activity }
        let waiting = doing.filter { $0 == .waiting }.count
        HStack(spacing: 5) {
            if canvas.rowsFolded {
                HStack(spacing: 3) {
                    ForEach(Array(doing.filter { $0 != .waiting }.prefix(4).enumerated()), id: \.offset) { _, activity in
                        Circle().fill(activity?.cableColour ?? .primary.opacity(0.25)).frame(width: 5, height: 5)
                    }
                }
            }
            if waiting > 0 {
                Text(verbatim: "\(waiting)")
                    .font(.system(size: 10, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.black.opacity(0.85))
                    .frame(minWidth: 16, minHeight: 16)
                    .background(Color.orange, in: Capsule())
                    .help(AppLocalization.format("%@ waiting for you", waiting))
                    .accessibilityLabel(AppLocalization.format("%@ waiting for you", waiting))
            }
            Button { browser.foldCanvas(tab) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.primary.opacity(hovering ? 0.8 : 0.4))
                    .rotationEffect(.degrees(canvas.rowsFolded ? 0 : 90))
                    .frame(width: 18, height: 18)
                    .background(.primary.opacity(hovering ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(AppLocalization.text(canvas.rowsFolded ? "Unfold Terminals" : "Fold Terminals"))
            .accessibilityLabel(AppLocalization.text(canvas.rowsFolded ? "Unfold Terminals" : "Fold Terminals"))
        }
        .animation(Motion.reduced ? nil : Motion.quick, value: canvas.rowsFolded)
    }
}

/// At the column's foot, while any agent is alive: how many work and how
/// many wait for you, and the way to all of them.
struct AgentsTally: View {
    let browser: Browser
    @ObservedObject private var watch = AgentWatch.shared
    @Environment(\.greys) private var greys
    @State private var hovering = false

    /// What the foot's other doors leave to it.
    @MainActor static var width: CGFloat { TerminalSession.tally.alive == 0 ? 0 : 62 }

    var body: some View {
        let tally = TerminalSession.tally
        if tally.alive > 0 {
            Button { browser.show(InternalPage(.agents)) } label: {
                HStack(spacing: 7) {
                    if tally.working > 0 { count(tally.working, "circle.fill", 6, AgentActivity.working.colour) }
                    if tally.waiting > 0 { count(tally.waiting, "questionmark.circle.fill", 10, AgentActivity.waiting.colour) }
                    if tally.working == 0, tally.waiting == 0 { count(tally.alive, "circle.fill", 6, .primary.opacity(0.3)) }
                }
                .padding(.horizontal, 7)
                .frame(height: 24)
                .background(hovering ? greys.hover : .clear, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .onHover { hovering = $0 }
            .help(words(tally))
            .accessibilityLabel(words(tally))
        }
    }

    private func count(_ number: Int, _ symbol: String, _ size: CGFloat, _ colour: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: size)).foregroundStyle(colour)
            Text(verbatim: "\(number)").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(greys.muted)
        }
    }

    private func words(_ tally: (working: Int, waiting: Int, alive: Int)) -> String {
        var said: [String] = []
        if tally.working > 0 { said.append(AppLocalization.format("%@ at work", tally.working)) }
        if tally.waiting > 0 { said.append(AppLocalization.format("%@ waiting for you", tally.waiting)) }
        return AppLocalization.text("Terminal Agents") + (said.isEmpty ? "" : ": " + said.joined(separator: ", "))
    }
}

/// The tab in front, on the plain dark sidebar: a card, as the canvas's are.
struct LiveRowCard: View {
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(LinearGradient(colors: [.white.opacity(0.055), .clear], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.15), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                                        lineWidth: 1))
    }
}

/// What a terminal's right click has over a page's.
struct TerminalMenu: View {
    let browser: Browser
    let tab: Tab
    let terminal: TerminalSession

    var body: some View {
        if terminal.agentAlive {
            Button(AppLocalization.text("Stop Agent…")) {
                AgentWatch.shared.askToStop(terminal.name, title: LiveAgent.title(terminal.liveAgent, folder: terminal.folder))
            }
        }
        Button(AppLocalization.text("Open Terminal Here")) { browser.newTerminalTab(in: terminal.folder, shy: tab.shy) }
        // Kept out of a private tab: the page is never private.
        if !tab.shy { Button(AppLocalization.text("View Changes")) { browser.showChanges(in: terminal.folder) } }
        Button(AppLocalization.text("Show in Finder")) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: terminal.folder)])
        }
        Divider()
    }
}

extension Browser {
    /// The terminals under a canvas folded in the sidebar. The one you are
    /// on keeps its row, as in a folded group. Only left out where rows are
    /// drawn and counted, never where the row itself is put in order: from
    /// there (hiddenRowIDs), what is left out is gone.
    var foldedAway: Set<Tab.ID> {
        guard prefs.sidebar else { return [] }
        let folded = Set(tabs.filter { $0.canvas?.rowsFolded == true }.map(\.id))
        guard !folded.isEmpty else { return [] }
        var off = Set<Tab.ID>()
        for (head, terminals) in canvasTerminals() where folded.contains(head) { off.formUnion(terminals.map(\.id)) }
        if let activeID { off.remove(activeID) }
        return off
    }

    /// A place among the loose rows in sight, as move(_:within:to:) and
    /// moveDisplayedTab count it: among all of them.
    func looseSlot(_ shown: Int) -> Int {
        let away = foldedAway
        guard !away.isEmpty else { return shown }
        let all = prefs.usesTabGroups ? tabs(in: nil).filter(standsInRow) : displayedTabs.filter { $0.pin == nil }
        let rows = all.filter { !away.contains($0.id) }
        guard rows.indices.contains(shown) else { return shown + all.count - rows.count }
        return all.firstIndex { $0.id == rows[shown].id } ?? shown
    }

    func foldCanvas(_ tab: Tab) {
        guard let canvas = tab.canvas else { return }
        withAnimation(Motion.settle) {
            objectWillChange.send()
            canvas.foldRows()
        }
    }

    /// Two agents of one kind in one folder are told apart by the number
    /// the canvas gives the second.
    func numberCanvasTerminals() {
        var numbers: [String: Int] = [:]
        for canvas in tabs.compactMap(\.canvas) {
            for folder in canvas.folders {
                for slot in CanvasAgent.slots(in: canvas.terminalNames(for: folder, privateTab: canvas.isPrivate)) where slot.number > 1 {
                    numbers[slot.name] = slot.number
                }
            }
        }
        for tab in tabs {
            guard let name = tab.terminal?.name else { continue }
            if tab.terminalNumber != numbers[name] { tab.terminalNumber = numbers[name] }
        }
    }
}
