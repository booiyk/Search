import AppKit
import SwiftUI

/// x: kanvas agen. Satu kotak agen di tengah, kotak-kotak folder di
/// sekelilingnya, dihubungkan dengan kabel. Folder bisa ditambah, digeser,
/// dihapus, disambung atau diputus, dan posisinya disimpan. Agen di tengah
/// menentukan agen utama (Codex, Claude Code, atau OpenCode) yang dijalankan
/// dari folder.
///
/// Kartu kaca mengikuti tema aplikasi. Warna titik dan garis menandai
/// sambungan tiap folder ke agen.

/// Agen yang bisa dipilih di node tengah.
enum CanvasAgent: String, CaseIterable, Codable {
    case codex, claude, opencode
    /// Whatever command Settings › Browsing › Terminal names.
    case custom

    static let customKey = "terminal.agent"

    /// What the menus offer: your own only once it has a command.
    static var offered: [CanvasAgent] { allCases.filter { !$0.command.isEmpty } }

    /// The agents of a folder that have a terminal, each with the number it
    /// shows from the second on. A folder's `terminals` are kept under the
    /// agent's name ("claude"), further ones as "claude#2".
    struct Slot: Equatable {
        let agent: CanvasAgent
        let number: Int
        let name: String

        var label: String { number == 1 ? agent.tabLabel : "\(agent.tabLabel) \(number)" }
    }

    func key(_ number: Int) -> String { number == 1 ? rawValue : "\(rawValue)#\(number)" }

    static func slots(in terminals: [String: String]) -> [Slot] {
        terminals.compactMap { key, name -> Slot? in
            let parts = key.split(separator: "#", maxSplits: 1)
            guard let agent = parts.first.flatMap({ CanvasAgent(rawValue: String($0)) }) else { return nil }
            if parts.count == 1 { return Slot(agent: agent, number: 1, name: name) }
            guard let number = Int(parts[1]), number > 1 else { return nil }
            return Slot(agent: agent, number: number, name: name)
        }
        .sorted { a, b in
            let one = allCases.firstIndex(of: a.agent)!, other = allCases.firstIndex(of: b.agent)!
            return one == other ? a.number < b.number : one < other
        }
    }

    var title: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude Code"
        case .opencode: return "OpenCode"
        case .custom: return customName
        }
    }

    /// "aider --model x" is shown as "aider".
    private var customName: String {
        let word = command.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        return word.isEmpty ? AppLocalization.text("Your own") : (word as NSString).lastPathComponent
    }

    /// Terminal sudah masuk ke folder pilihan sebelum perintah ini dijalankan.
    var command: String {
        switch self {
        case .codex: return #"codex --cd "$PWD""#
        case .custom: return (Store.settings.string(forKey: Self.customKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        default: return rawValue
        }
    }

    /// Nama pendek di judul tab.
    var tabLabel: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude"
        case .opencode: return "OpenCode"
        case .custom: return customName
        }
    }
}

struct CanvasNode: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var path: String
    /// Jarak dari titik tengah kanvas, di mana agen berada.
    var x: Double
    var y: Double
    /// Tersambung ke agen di tengah (digambar sebagai kabel).
    var connected = true
    /// Nomor warna di palet. Kosong untuk berkas lama; diisi otomatis saat dibuka.
    var colorIndex: Int? = nil
    /// Agent commands and their tmux sessions, retained across tab/session restore.
    var terminals: [String: String]? = nil
    /// Tmux session names the user dragged out from under this canvas:
    /// they stay ordinary tabs until dragged back under it.
    var detached: [String]? = nil
}

private struct CanvasFile: Codable {
    var folders: [CanvasNode] = []
    /// Agen utama yang dipilih di node tengah. Kosong untuk berkas lama.
    var agent: String? = nil
    /// Perbesaran papan. Kosong untuk berkas lama: satu kali.
    var zoom: Double? = nil
    /// Geseran kotak agen dari tengah papan. Kosong untuk berkas lama: di tengah.
    var agentX: Double? = nil
    var agentY: Double? = nil
    /// Nama kanvas. Kosong untuk kanvas pertama dan berkas lama.
    var name: String? = nil
    /// Terminalnya dilipat di sidebar. Kosong untuk berkas lama: terbuka.
    var folded: Bool? = nil
}

@MainActor
final class CanvasSession: ObservableObject {
    /// Nama berkas simpanannya. Sama setelah aplikasi dibuka lagi.
    let id: String
    @Published private(set) var folders: [CanvasNode] = []
    /// Agen utama yang dijalankan dari folder.
    @Published private(set) var agent: CanvasAgent = .codex
    /// Perbesaran papan kanvas: dua jari untuk mencubitnya, tombol di pojok
    /// untuk yang memakai tetikus.
    @Published var zoom: CGFloat = 1
    /// Geseran kotak agen dari tengah papan, dalam koordinat papan (belum
    /// dikali zoom): diseret seperti foldernya.
    @Published private(set) var agentOffset: CGPoint = .zero
    @Published private var privateTerminals: [UUID: [String: String]] = [:]
    /// Nama yang diberikan; kosong untuk kanvas pertama sebelum dinamai.
    @Published private(set) var name: String?
    var title: String { name ?? AppLocalization.text("Canvas") }
    var isPrivate: Bool { file == nil }
    /// Its terminals are put away under its row in the sidebar.
    @Published private(set) var rowsFolded = false

    func foldRows() {
        rowsFolded.toggle()
        save()
    }

    /// The board as it was before a change, for ⌘Z and ⇧⌘Z; this run only.
    private struct Board: Equatable {
        var folders: [CanvasNode]
        var agent: CanvasAgent
        var offset: CGPoint
    }
    @Published private var undos: [Board] = []
    @Published private var redos: [Board] = []
    /// A drag moves a box many times and is one step.
    private var dragging = false
    var canUndo: Bool { !undos.isEmpty }
    var canRedo: Bool { !redos.isEmpty }
    private var board: Board { Board(folders: folders, agent: agent, offset: agentOffset) }

    private func remember() {
        undos.append(board)
        if undos.count > 50 { undos.removeFirst() }
        redos.removeAll()
    }

    /// Terminals opened since stay with their folder: undoing where a box
    /// stood doesn't lose the agent started in it meanwhile.
    private func restore(_ old: Board) {
        let now = Dictionary(folders.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        folders = old.folders.map { node in
            guard let live = now[node.id] else { return node }
            var node = node
            node.terminals = live.terminals
            node.detached = live.detached
            return node
        }
        agent = old.agent
        agentOffset = old.offset
        save()
    }

    @discardableResult
    func undo() -> Bool {
        guard let last = undos.popLast() else { return false }
        redos.append(board)
        restore(last)
        return true
    }

    @discardableResult
    func redo() -> Bool {
        guard let next = redos.popLast() else { return false }
        undos.append(board)
        restore(next)
        return true
    }

    static let zoomLimits: ClosedRange<CGFloat> = 0.4...2.5
    private let file: URL?
    /// In the Trash: nothing still on screen may write it back.
    private var gone = false

    init(id: String? = nil, privateTab: Bool = false) {
        let key = id ?? String(UUID().uuidString.prefix(8)).lowercased()
        self.id = key
        // A private canvas starts empty and never reads or migrates the shared file.
        if privateTab {
            file = nil
            return
        }
        file = CanvasSession.directory().appendingPathComponent("canvas-\(key).json")
        if let file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(CanvasFile.self, from: data) {
            folders = saved.folders
            if let raw = saved.agent, let kind = CanvasAgent(rawValue: raw) {
                agent = kind
            }
            name = saved.name
            rowsFolded = saved.folded ?? false
            if let zoom = saved.zoom {
                self.zoom = min(max(CGFloat(zoom), Self.zoomLimits.lowerBound), Self.zoomLimits.upperBound)
            }
            if let x = saved.agentX, let y = saved.agentY {
                agentOffset = CGPoint(x: x, y: y)
            }
        }
        assignColors()
    }

    private static func directory() -> URL {
        let folder = Store.file("canvas")
        if !Store.testing {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let old = base.appendingPathComponent("x/canvas", isDirectory: true)
            migrate(from: old, to: folder)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Keep the original intact, and never replace a canvas already saved here.
    static func migrate(from old: URL, to folder: URL) {
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try? FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.copyItem(at: old, to: folder)
    }

    func save() {
        guard let file, !gone else { return }
        let snapshot = CanvasFile(folders: folders, agent: agent.rawValue, zoom: Double(zoom),
                                  agentX: Double(agentOffset.x), agentY: Double(agentOffset.y),
                                  name: name, folded: rowsFolded ? true : nil)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: file, options: .atomic)
    }

    // MARK: several canvases

    /// The one "Open Canvas" opens.
    static let main = "utama"

    struct Saved: Identifiable, Equatable {
        let id: String
        let title: String
    }

    /// Every canvas kept on this Mac, the first one first, then by name.
    static func saved() -> [Saved] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory(), includingPropertiesForKeys: nil)) ?? []
        let found = files.compactMap { file -> Saved? in
            let stem = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "json", stem.hasPrefix("canvas-"), let data = try? Data(contentsOf: file),
                  let canvas = try? JSONDecoder().decode(CanvasFile.self, from: data) else { return nil }
            return Saved(id: String(stem.dropFirst("canvas-".count)), title: canvas.name ?? AppLocalization.text("Canvas"))
        }
        return found.sorted {
            if ($0.id == main) != ($1.id == main) { return $0.id == main }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    /// The folders on every canvas kept on this Mac, and on those open.
    static func folders() -> Set<String> {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory(), includingPropertiesForKeys: nil)) ?? []
        return Set(files.filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("canvas-") }
            .compactMap { try? Data(contentsOf: $0) }
            .compactMap { try? JSONDecoder().decode(CanvasFile.self, from: $0) }
            .flatMap { $0.folders.map(\.path) })
    }

    /// A new, empty canvas on disk, with the first free "Canvas 2" for a name.
    static func create() -> String {
        let taken = Set(saved().map(\.title))
        var number = 2
        while taken.contains(AppLocalization.format("Canvas %@", number)) { number += 1 }
        let canvas = CanvasSession()
        canvas.name = AppLocalization.format("Canvas %@", number)
        canvas.save()
        return canvas.id
    }

    func rename(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != name else { return }
        name = text
        save()
    }

    /// Its file to the Trash. False, and nothing changed, where that failed.
    func discard() -> Bool {
        guard let file else { return false }
        if FileManager.default.fileExists(atPath: file.path) {
            // A test world's canvases never reach the person's Trash.
            let moved = Store.testing ? (try? FileManager.default.removeItem(at: file)) != nil
                                      : (try? FileManager.default.trashItem(at: file, resultingItemURL: nil)) != nil
            guard moved else { return false }
        }
        gone = true
        return true
    }

    /// Memberi tiap folder warna yang belum dipakai folder lain.
    private func assignColors() {
        var used = Set(folders.compactMap { $0.colorIndex })
        for i in folders.indices where folders[i].colorIndex == nil {
            let free = (0..<CanvasStyle.palette.count).first { !used.contains($0) }
                ?? (i % CanvasStyle.palette.count)
            folders[i].colorIndex = free
            used.insert(free)
        }
    }

    func color(for node: CanvasNode) -> Color {
        let index = node.colorIndex ?? 0
        return CanvasStyle.palette[index % CanvasStyle.palette.count]
    }

    /// Dialog pemilih folder bawaan macOS: x hanya tahu folder yang kamu pilih.
    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = AppLocalization.text("Add")
        panel.message = AppLocalization.text("Choose a folder to add to the canvas")
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    /// Dropped from the Finder: the folders among them. False if none was.
    func drop(_ urls: [URL]) -> Bool {
        let dropped = urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        add(dropped)
        return !dropped.isEmpty
    }

    func add(_ urls: [URL]) {
        guard urls.contains(where: { url in !folders.contains { $0.path == url.path } }) else { return }
        remember()
        for url in urls where !folders.contains(where: { $0.path == url.path }) {
            // Tersebar melingkar di sekitar agen, tidak bertumpuk.
            let angle = Double(folders.count) * 2.399963
            let radius = 270.0 + Double(folders.count) * 10.0
            folders.append(CanvasNode(name: url.lastPathComponent, path: url.path,
                                      x: cos(angle) * radius, y: sin(angle) * radius))
            assignColors()
        }
        save()
    }

    func move(_ id: UUID, to point: CGPoint) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        if !dragging { remember(); dragging = true }
        folders[index].x = Double(point.x)
        folders[index].y = Double(point.y)
    }

    /// Perbesaran papan, dibatasi supaya papan tidak hilang atau raksasa.
    /// `persist` false selama cubit masih berjalan; disimpan saat dilepas.
    func setZoom(_ value: CGFloat, persist: Bool = true) {
        zoom = min(max(value, Self.zoomLimits.lowerBound), Self.zoomLimits.upperBound)
        if persist { save() }
    }

    func zoomBy(_ factor: CGFloat) { setZoom(zoom * factor) }

    func resetZoom() { setZoom(1) }

    /// Kotak agen diseret, dalam koordinat papan.
    func moveAgent(to point: CGPoint) {
        if !dragging { remember(); dragging = true }
        agentOffset = point
    }

    /// A box let go, a folder's or the agent's.
    func commitMove() {
        dragging = false
        save()
    }

    func toggleConnection(_ id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        remember()
        folders[index].connected.toggle()
        save()
    }

    func setAgent(_ kind: CanvasAgent) {
        guard kind != agent else { return }
        remember()
        agent = kind
        save()
    }

    func remove(_ id: UUID) {
        guard folders.contains(where: { $0.id == id }) else { return }
        remember()
        folders.removeAll { $0.id == id }
        save()
    }

    /// The cables: the main agent, started in every folder joined to it (or
    /// found again where it is still at work), one after another. The canvas
    /// stays in front.
    /// `task`: given to each, one just started or one already there. An agent
    /// that is asking you something, or hasn't said what it is doing, isn't
    /// sent it (TerminalSession.give), and is named afterwards.
    @discardableResult
    func launchConnected(task: String? = nil, in browser: Browser, privateTab: Bool = false) async -> [Tab] {
        let board = browser.activeID
        var opened: [Tab] = [], missed: [String] = []
        for node in folders.filter(\.connected).sorted(by: { $0.y < $1.y }) {
            let before = terminalNames(for: node, privateTab: privateTab)[agent.rawValue]
            let tab = await launch(node, agent: agent, task: task, in: browser, privateTab: privateTab)
            if let tab { opened.append(tab) }
            if let task {
                // A new terminal was started with it; one found again is told.
                let started = tab != nil && tab?.terminal?.name != before
                if !started, tab?.terminal?.give(task: task) != true { missed.append(node.name) }
            }
            // Back here before the next: launch stops where another tab was
            // picked meanwhile.
            if let home = browser.tabs.first(where: { $0.id == board }) { browser.focusPane(home) }
        }
        if !missed.isEmpty {
            browser.announce(AppLocalization.format("Not sent to %@: the agent there is waiting for you or can't be read. Open its terminal.",
                                                    missed.joined(separator: ", ")))
        } else if task != nil {
            browser.announce(AppLocalization.format("Task sent to %@ folders", opened.count))
        }
        return opened
    }

    /// The number a further terminal of `agent` takes: the first whose tab
    /// is gone and can't be brought back.
    func freeNumber(for node: CanvasNode, agent: CanvasAgent, in browser: Browser, privateTab: Bool) -> Int {
        let names = terminalNames(for: node, privateTab: privateTab)
        let kept = browser.recoverableTerminalSessions
        var number = 1
        while let name = names[agent.key(number)],
              kept.contains(name) || browser.tabs.contains(where: { $0.terminal?.name == name }) { number += 1 }
        return number
    }

    /// `another`: a further terminal beside the ones the folder has.
    @discardableResult
    func launch(_ node: CanvasNode, agent: CanvasAgent, another: Bool = false, task: String? = nil, in browser: Browser, privateTab: Bool = false) async -> Tab? {
        guard !agent.command.isEmpty else { return nil }
        var isFolder: ObjCBool = false
        guard node.path.hasPrefix("/"), FileManager.default.fileExists(atPath: node.path, isDirectory: &isFolder),
              isFolder.boolValue, FileManager.default.isExecutableFile(atPath: node.path) else {
            browser.announce(AppLocalization.format("The folder %@ could not be opened. Check its location and permissions.", node.name))
            return nil
        }
        let number = another ? freeNumber(for: node, agent: agent, in: browser, privateTab: privateTab) : 1
        let key = agent.key(number)
        if !another, let name = terminalNames(for: node, privateTab: privateTab)[key] {
            // A restored terminal may be an ordinary shell in Home. Only return to a
            // live agent in this folder, leaving other tabs and their work intact.
            let source = browser.activeID
            let status = await TerminalSession.agentStatus(name)
            guard browser.activeID == source, terminalNames(for: node, privateTab: privateTab)[agent.rawValue] == name else { return nil }
            let target = URL(fileURLWithPath: node.path).resolvingSymlinksInPath().path
            func matches(_ path: String?) -> Bool {
                guard let path, path.hasPrefix("/") else { return false }
                return URL(fileURLWithPath: path).resolvingSymlinksInPath().path == target
            }
            if let tab = browser.tabs.first(where: { $0.shy == privateTab && $0.terminal?.name == name }),
               let session = tab.terminal, session.isRunning,
               (status?.running ?? session.agentRunning) == true, matches(status?.directory ?? session.agentDirectory) {
                browser.focusPane(tab)
                return tab
            }
            if !privateTab, status?.running == true, matches(status?.directory),
               let ghost = browser.ghosts.last(where: { $0.url.scheme == "x-terminal" && $0.url.host == name }) {
                browser.reopen(ghost)
                if let tab = browser.tabs.first(where: { !$0.shy && $0.terminal?.name == name }) {
                    browser.focusPane(tab)
                    return tab
                }
            }
        }
        let tab = browser.startAgent(in: node.path, command: agent.command, label: node.name + " · " + CanvasAgent.Slot(agent: agent, number: number, name: "").label, shy: privateTab, prompt: task)
        if let index = folders.firstIndex(where: { $0.id == node.id }), let name = tab.terminal?.name {
            if privateTab {
                if privateTerminals[node.id] == nil { privateTerminals[node.id] = [:] }
                privateTerminals[node.id]?[key] = name
            } else {
                if folders[index].terminals == nil { folders[index].terminals = [:] }
                folders[index].terminals?[key] = name
                save()
            }
            // The terminal stands under this canvas in the row from now on.
            browser.arrangeCanvasTabs()
        }
        return tab
    }

    func terminalNames(for node: CanvasNode, privateTab: Bool = false) -> [String: String] {
        privateTab ? privateTerminals[node.id] ?? [:] : folders.first(where: { $0.id == node.id })?.terminals ?? [:]
    }

    /// A terminal dragged out from under this canvas (or back under it):
    /// its session name leaves or rejoins the node's detached list.
    func setDetached(_ name: String, _ detached: Bool, privateTab: Bool = false) {
        for index in folders.indices {
            let names: [String] = privateTab ? (privateTerminals[folders[index].id].map { Array($0.values) } ?? [])
                                             : (folders[index].terminals.map { Array($0.values) } ?? [])
            guard names.contains(name) else { continue }
            var list = folders[index].detached ?? []
            if detached {
                if !list.contains(name) { list.append(name) }
            } else {
                list.removeAll { $0 == name }
            }
            folders[index].detached = list
            save()
            return
        }
    }
}

// MARK: - tampilan

struct CanvasTabView: View {
    @ObservedObject var session: CanvasSession
    var browser: Browser?
    var privateTab = false
    /// The zoom a pinch started from, while it runs.
    @State private var magnifyBase: CGFloat?
    /// A folder from the Finder is over the board.
    @State private var landing = false
    @State private var repositories: [UUID: FolderGit] = [:]
    /// The task for every folder is being written.
    @State private var writing = false
    /// What each agent is doing, on its cable and in the main card.
    @ObservedObject private var watch = AgentWatch.shared

    var body: some View {
        ZStack {
            // Under the window's title bar too, where the controls stay out.
            CanvasBackground().ignoresSafeArea()
            if session.folders.isEmpty {
                GeometryReader { proxy in
                    ScrollView {
                        CanvasWelcome(session: session, compact: proxy.size.height < 320 || proxy.size.width < 290)
                            .padding(12)
                            .frame(maxWidth: .infinity)
                    }
                    .defaultScrollAnchor(.center)
                    .scrollBounceBehavior(.basedOnSize)
                    .background { CanvasGrid(zoom: 1).allowsHitTesting(false).accessibilityHidden(true) }
                    // The way back to the others, where the card leaves room.
                    .overlay(alignment: .topLeading) {
                        if let browser, !privateTab, proxy.size.height > 420 {
                            CanvasBar { CanvasMenu(session: session, browser: browser).padding(.horizontal, 6) }.padding(14)
                        }
                    }
                }
            } else {
                // Urutkan baris dari atas ke bawah untuk mengurangi persilangan garis.
                let connected = session.folders.filter(\.connected).sorted { $0.y < $1.y }
                GeometryReader { proxy in
                    let area = boardArea(in: proxy.size, rows: connected.count)
                    ScrollView([.horizontal, .vertical]) {
                        board(center: CGPoint(x: -area.minX, y: -area.minY), connected: connected)
                            .frame(width: area.width * session.zoom, height: area.height * session.zoom)
                            // Over the whole room too, where a board made
                            // smaller leaves some of it.
                            .background {
                                CanvasGrid(zoom: session.zoom)
                                    .frame(width: max(proxy.size.width, area.width * session.zoom),
                                           height: max(proxy.size.height, area.height * session.zoom))
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                    }
                    .defaultScrollAnchor(.center)
                    .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                let base = magnifyBase ?? session.zoom
                                magnifyBase = base
                                session.setZoom(base * value.magnification, persist: false)
                            }
                            .onEnded { _ in
                                magnifyBase = nil
                                session.save()
                            }
                    )
                }
                .overlay(alignment: .topLeading) { mainBar(connected: connected.count).padding(14) }
                .overlay(alignment: .bottomTrailing) { zoomBar.padding(14) }
            }
        }
        .overlay {
            if landing {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.primary.opacity(0.04))
                    .strokeBorder(.primary.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in session.drop(urls) } isTargeted: { landing = $0 }
        .task(id: session.folders.map(\.path)) { await followRepositories() }
    }

    /// Which canvas, and what to do with it.
    private func mainBar(connected: Int) -> some View {
        CanvasBar {
            if let browser, !privateTab {
                CanvasMenu(session: session, browser: browser).padding(.horizontal, 6)
                CanvasBarRule()
            }
            Button(action: session.addFolder) {
                Label(AppLocalization.text("Add folder"), systemImage: "plus")
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            CanvasBarRule()
            CanvasBarButton(symbol: "text.bubble", label: AppLocalization.text("One task for every connected folder")) { writing = true }
                .disabled(connected == 0 || !session.agent.takesTask)
                .popover(isPresented: $writing, arrowEdge: .bottom) {
                    CanvasTask(session: session, folders: connected) { task in
                        writing = false
                        runAll(task: task)
                    }
                }
        }
    }

    /// How it is seen, out of the way of the rest.
    private var zoomBar: some View {
        CanvasBar {
            CanvasBarButton(symbol: "arrow.uturn.backward", label: AppLocalization.text("Undo (⌘Z)")) { session.undo() }
                .disabled(!session.canUndo)
            CanvasBarRule()
            CanvasBarButton(symbol: "minus", label: AppLocalization.text("Zoom canvas out")) { session.zoomBy(0.8) }
                .disabled(session.zoom <= CanvasSession.zoomLimits.lowerBound)
            Button(action: session.resetZoom) {
                Text("\(Int((session.zoom * 100).rounded()))%")
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 38, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(session.zoom == 1)
            .help(AppLocalization.text("Reset canvas zoom"))
            CanvasBarButton(symbol: "plus", label: AppLocalization.text("Zoom canvas in")) { session.zoomBy(1.25) }
                .disabled(session.zoom >= CanvasSession.zoomLimits.upperBound)
        }
    }

    /// The agent in every connected folder, with one task for all or none.
    private func runAll(task: String?) {
        guard let browser else { return }
        Task { await session.launchConnected(task: task, in: browser, privateTab: privateTab) }
    }

    /// The branches, read while the board is on screen and x is in front:
    /// four times a minute, and less often where a repository is slow to read.
    private func followRepositories() async {
        while !Task.isCancelled {
            let began = Date()
            if NSApp.isActive || repositories.isEmpty {
                var read: [UUID: FolderGit] = [:]
                for node in session.folders {
                    read[node.id] = await FolderGit.read(node.path)
                    if Task.isCancelled { return }
                }
                if read != repositories { repositories = read }
            }
            do { try await Task.sleep(for: .seconds(max(15, Date().timeIntervalSince(began) * 10))) } catch { return }
        }
    }

    // Pertahankan agen di tengah jika muat. Pakai ruang kosong di sisi lain
    // sebelum membuat panel sempit perlu digulir. Posisi berkas tetap sama.
    private func boardArea(in size: CGSize, rows: Int) -> CGRect {
        let height = CanvasStyle.agentHeight(rows: rows)
        var area = CGRect(x: -CanvasStyle.agentWidth / 2 + session.agentOffset.x,
                          y: -height / 2 + session.agentOffset.y,
                          width: CanvasStyle.agentWidth, height: height)
        for node in session.folders {
            area = area.union(CGRect(x: node.x - CanvasStyle.folderWidth / 2,
                                     y: node.y - CanvasStyle.folderHeight / 2,
                                     width: CanvasStyle.folderWidth, height: CanvasStyle.folderHeight))
        }
        area = area.insetBy(dx: -16, dy: -16)
        // Room for the bars over it.
        area.origin.y -= 48
        area.size.height += 96
        let width = max(area.width, size.width)
        let depth = max(area.height, size.height)
        return CGRect(x: max(area.maxX - width, min(-width / 2, area.minX)),
                      y: max(area.maxY - depth, min(-depth / 2, area.minY)),
                      width: width, height: depth)
    }

    private func board(center: CGPoint, connected: [CanvasNode]) -> some View {
        // Everything on the board is placed in board coordinates, then
        // multiplied by the zoom: boxes scale about their own centres,
        // cables and drags follow the same factor.
        let zoom = session.zoom
        let agentCenter = CGPoint(x: center.x + session.agentOffset.x,
                                  y: center.y + session.agentOffset.y)
        let top = center.y - CanvasStyle.agentHeight(rows: connected.count) / 2
        func scaled(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * zoom, y: point.y * zoom)
        }
        let states = Dictionary(uniqueKeysWithValues: session.folders.map { ($0.id, NodeState($0, in: session, privateTab: privateTab)) })
        return ZStack {
            ForEach(Array(connected.enumerated()), id: \.element.id) { index, node in
                let side = (node.x - session.agentOffset.x) < 0 ? CGFloat(-1) : 1
                let row = CanvasStyle.rowHeight * (CGFloat(index) + 0.5)
                let from = scaled(CGPoint(x: agentCenter.x + side * CanvasStyle.agentWidth / 2,
                                          y: top + session.agentOffset.y + CanvasStyle.agentRowsTop + row))
                let port = node.folderPort
                let to = scaled(CGPoint(x: center.x + node.x + port.x, y: center.y + node.y + port.y))
                let bend = min(80, max(10, abs(to.x - from.x) * 0.5))
                let cable = Path { path in
                    path.move(to: from)
                    let turn = port.y == 0 ? CGPoint(x: to.x + (port.x < 0 ? -bend : bend), y: to.y)
                                           : CGPoint(x: to.x, y: (from.y + to.y) / 2)
                    path.addCurve(to: to, control1: CGPoint(x: from.x + side * bend, y: from.y),
                                  control2: turn)
                }
                let doing = states[node.id]?.activity
                cable
                    .stroke(doing?.cableColour.map { AnyShapeStyle($0.opacity(0.62)) } ?? AnyShapeStyle(.primary.opacity(0.2)),
                            style: StrokeStyle(lineWidth: max(1.2, 1.6 * zoom), lineCap: .round))
                    .allowsHitTesting(false)
                if doing == .working, !Motion.reduced {
                    CableLight(path: cable.cgPath, colour: .systemGreen)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }

            AgentBox(session: session, rows: connected, states: states, zoom: zoom) { runAll(task: nil) }
                .scaleEffect(zoom)
                .position(scaled(agentCenter))

            ForEach(session.folders) { node in
                FolderBox(
                    node: node,
                    accent: session.color(for: node),
                    defaultAgent: session.agent,
                    browser: browser,
                    privateTab: privateTab,
                    zoom: zoom,
                    terminals: session.terminalNames(for: node, privateTab: privateTab),
                    repository: repositories[node.id],
                    doing: states[node.id]?.activity,
                    move: { session.move(node.id, to: $0) },
                    commit: { session.commitMove() },
                    toggle: { session.toggleConnection(node.id) },
                    remove: { session.remove(node.id) },
                    launch: { agent, another in
                        if let browser {
                            Task { await session.launch(node, agent: agent, another: another, in: browser, privateTab: privateTab) }
                        }
                    }
                )
                .scaleEffect(zoom)
                .position(scaled(CGPoint(x: center.x + node.x, y: center.y + node.y)))
            }
        }
    }
}

/// What the agents of one folder are doing, said as one.
@MainActor
struct NodeState {
    let activity: AgentActivity?
    /// "At work", "Waiting for you"…; nil for a folder with no agent alive.
    let title: String?

    init(_ node: CanvasNode, in session: CanvasSession, privateTab: Bool) {
        let names = session.terminalNames(for: node, privateTab: privateTab).values
        activity = names.compactMap { TerminalSession.activity(of: $0) }.max { $0.weight < $1.weight }
        title = activity?.title ?? (names.contains { TerminalSession.open($0)?.agentRunning == true } ? AppLocalization.text("Active") : nil)
    }
}

private struct CanvasWelcome: View {
    @ObservedObject var session: CanvasSession
    let compact: Bool

    var body: some View {
        VStack(spacing: 0) {
            if compact {
                HStack {
                    AgentIcon(agent: session.agent, size: 29)
                    Text(AppLocalization.text("Agent Canvas")).font(.headline)
                }
            } else {
                AgentIcon(agent: session.agent, size: 54)
                Text(AppLocalization.text("Agent Canvas"))
                    .font(.system(size: 23, weight: .semibold))
                    .padding(.top, 14)
                Text(AppLocalization.text("Choose an agent, then add a project folder."))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 5)
            }
            HStack {
                Text(AppLocalization.text(compact ? "Agent" : "Main agent")).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                CanvasAgentMenu(session: session)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(.primary.opacity(0.055), in: Capsule())
            .padding(.top, compact ? 12 : 22)

            Button(action: session.addFolder) {
                Label(AppLocalization.text("Add folder"), systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(Palette.ink, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 10)
        }
        .padding(compact ? 16 : 24)
        .frame(maxWidth: 326)
        .modifier(CanvasCard(radius: 24))
        .contextMenu { AgentChoices(session: session) }
    }
}

private struct AgentChoices: View {
    @ObservedObject var session: CanvasSession

    var body: some View {
        ForEach(CanvasAgent.offered, id: \.self) { kind in
            Button {
                session.setAgent(kind)
            } label: {
                if kind == session.agent {
                    Label(kind.title, systemImage: "checkmark")
                } else {
                    Text(kind.title)
                }
            }
        }
    }
}

private struct CanvasAgentMenu: View {
    @ObservedObject var session: CanvasSession
    /// The menu takes the room its words need: a long command of your own is
    /// cut here, or it would push the card's icon and button over its edges.
    private var name: String {
        let title = session.agent.title
        return title.count > 12 ? title.prefix(11) + "…" : title
    }

    var body: some View {
        Menu {
            AgentChoices(session: session)
        } label: {
            Text("\(name) \(Text(Image(systemName: "chevron.up.chevron.down")).font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary))")
                .font(.system(size: 13, weight: .semibold))
                .frame(minHeight: 18)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(AppLocalization.format("Main agent, %@", session.agent.title))
        .help(AppLocalization.text("Choose the main agent"))
    }
}

private extension CanvasNode {
    var agentSide: CGFloat { x < 0 ? -1 : 1 }

    // Garis dan tombol memakai titik yang sama, relatif terhadap pusat kartu.
    var folderPort: CGPoint {
        let half = CanvasStyle.folderWidth / 2
        if abs(x) >= CanvasStyle.agentWidth / 2 + half {
            return CGPoint(x: -agentSide * half, y: 0)
        }
        if abs(x) < CanvasStyle.agentWidth / 2 {
            return CGPoint(x: agentSide * half, y: 0)
        }
        return CGPoint(x: 0, y: (y < 0 ? 1 : -1) * CanvasStyle.folderHeight / 2)
    }
}

private struct AgentBox: View {
    @ObservedObject var session: CanvasSession
    let rows: [CanvasNode]
    let states: [UUID: NodeState]
    var zoom: CGFloat = 1
    let runAll: () -> Void
    @State private var dragStart: CGPoint?
    @State private var hovered = false
    @State private var overRun = false

    /// The one thing to know of them all: who waits, else who works.
    private var summary: (text: String, asks: Bool) {
        func count(_ activity: AgentActivity) -> Int { rows.filter { states[$0.id]?.activity == activity }.count }
        let waiting = count(.waiting), working = count(.working)
        if waiting > 0 { return (AppLocalization.format("%@ waiting for you", waiting), true) }
        if working > 0 { return (AppLocalization.format("%@ at work", working), false) }
        return (AppLocalization.format("%@ connected", rows.count), false)
    }

    var body: some View {
        let summary = summary, idle = rows.isEmpty || session.agent.command.isEmpty
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                AgentIcon(agent: session.agent, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    // A menu's words start a little inside it.
                    CanvasAgentMenu(session: session).padding(.leading, -3)
                    Text(summary.text)
                        .font(.system(size: 11))
                        .foregroundStyle(summary.asks ? AnyShapeStyle(Color.asking) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: runAll) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10.5))
                        .frame(width: 28, height: 28)
                        .background(.primary.opacity(overRun && !idle ? 0.16 : 0.08), in: Circle())
                        .opacity(idle ? 0.35 : 1)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { overRun = $0 }
                .disabled(idle)
                .help(AppLocalization.format("Run %@ in every connected folder", session.agent.title))
                .accessibilityLabel(AppLocalization.format("Run %@ in every connected folder", session.agent.title))
            }
            .padding(.leading, 13)
            .padding(.trailing, 12)
            .frame(height: CanvasStyle.headerHeight)
            .overlay(alignment: .bottom) { Rectangle().fill(.primary.opacity(0.07)).frame(height: 1) }

            VStack(spacing: 0) {
                if rows.isEmpty {
                    Text(AppLocalization.text("No connections yet"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(height: CanvasStyle.rowHeight)
                } else {
                    ForEach(rows) { node in
                        let state = states[node.id], left = (node.x - session.agentOffset.x) < 0
                        HStack(spacing: 8) {
                            Text(node.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                            if let title = state?.title {
                                Text(title)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(state?.activity == .waiting ? AnyShapeStyle(Color.asking) : AnyShapeStyle(.secondary))
                                    .fixedSize()
                            }
                        }
                        .padding(.horizontal, 15)
                        .frame(height: CanvasStyle.rowHeight)
                        .overlay(alignment: left ? .leading : .trailing) {
                            Socket(colour: state?.activity?.cableColour)
                                .offset(x: (left ? -1 : 1) * CanvasStyle.socketSize / 2)
                        }
                    }
                }
            }
            .padding(.vertical, CanvasStyle.bodyPad)
        }
        .frame(width: CanvasStyle.agentWidth)
        .modifier(CanvasCard(radius: 18, hovered: hovered))
        .onHover { hovered = $0 }
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    let origin = dragStart ?? session.agentOffset
                    dragStart = origin
                    session.moveAgent(to: CGPoint(x: origin.x + value.translation.width / zoom,
                                                  y: origin.y + value.translation.height / zoom))
                }
                .onEnded { _ in
                    dragStart = nil
                    session.commitMove()
                }
        )
        .help(AppLocalization.text("Drag to move the agent on the canvas"))
        .contextMenu { AgentChoices(session: session) }
    }
}

/// One task, written once and given to the agent in every connected folder.
private struct CanvasTask: View {
    @ObservedObject var session: CanvasSession
    let folders: Int
    let send: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    private var task: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var tooLong: Bool { task.utf8.count > CanvasAgent.taskLimit }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AppLocalization.format("Task for %@ in %@ folders", session.agent.title, folders))
                .font(.system(size: 13, weight: .semibold))
            TextEditor(text: $text)
                .font(.system(size: 13))
                .focused($focused)
                .frame(width: 340, height: 120)
                .accessibilityLabel(AppLocalization.text("One task for every connected folder"))
            HStack {
                Text(AppLocalization.text(tooLong ? "Too long. Put it in a file and name the file here."
                                                  : "Each agent works on its own, in its own folder."))
                    .font(.system(size: 11))
                    .foregroundStyle(tooLong ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                Spacer(minLength: 8)
                Button(AppLocalization.text("Send")) { send(task) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(task.isEmpty || tooLong)
            }
        }
        .padding(14)
        .frame(width: 368)
        .onAppear { focused = true }
    }
}

/// The canvas's name, and the way to the others.
private struct CanvasMenu: View {
    @ObservedObject var session: CanvasSession
    let browser: Browser

    var body: some View {
        Menu {
            ForEach(CanvasSession.saved()) { canvas in
                Button { browser.openCanvas(canvas.id) } label: {
                    if canvas.id == session.id { Label(canvas.title, systemImage: "checkmark") } else { Text(canvas.title) }
                }
            }
            Divider()
            Button(AppLocalization.text("New Canvas")) { browser.newCanvas() }
            Button(AppLocalization.text("Rename Canvas…")) {
                Ask.name(AppLocalization.text("Rename Canvas"), placeholder: AppLocalization.text("Name"), initial: session.title,
                         confirm: AppLocalization.text("Rename")) { session.rename($0) }
            }
            // The first is what "Open Canvas" opens: it stays.
            if session.id != CanvasSession.main {
                Button(AppLocalization.text("Delete Canvas…"), role: .destructive) {
                    Ask.sure(AppLocalization.format("Delete “%@”?", session.title),
                             detail: AppLocalization.text("It goes to the Trash. The project folders on it, and the terminals open now, stay as they are."),
                             confirm: AppLocalization.text("Delete")) { browser.deleteCanvas(session) }
                }
            }
        } label: {
            Text(session.title).font(.system(size: 13, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(AppLocalization.text("Go to another canvas, or make one"))
    }
}

private struct FolderBox: View {
    let node: CanvasNode
    let accent: Color
    let defaultAgent: CanvasAgent
    var browser: Browser?
    var privateTab = false
    var zoom: CGFloat = 1
    var terminals: [String: String] = [:]
    var repository: FolderGit?
    var doing: AgentActivity?
    let move: (CGPoint) -> Void
    let commit: () -> Void
    let toggle: () -> Void
    let remove: () -> Void
    /// The agent, and whether as a further terminal of its own.
    let launch: (CanvasAgent, Bool) -> Void
    @State private var start: CGPoint?
    @State private var hovered = false

    private func showChanges() { browser?.showChanges(in: node.path) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                FolderIcon(colour: accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.name)
                        .font(.system(size: 13, weight: .semibold))
                    // A repository's branch says more than the path, which
                    // the box's help still has.
                    Group {
                        if let repository {
                            HStack(spacing: 5) {
                                Text("\(Image(systemName: "arrow.triangle.branch")) \(repository.branch)")
                                    .truncationMode(.middle)
                                if !repository.away.isEmpty { Text(repository.away).fixedSize() }
                                if repository.changed > 0 {
                                    ChangesBadge(count: repository.changed, open: browser == nil || privateTab ? nil : showChanges)
                                }
                            }
                            .help(repository.line)
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel(repository.line)
                        } else {
                            Text((node.path as NSString).abbreviatingWithTildeInPath)
                                .truncationMode(.head)
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
            if let browser, !terminals.isEmpty {
                CanvasAgentLinks(browser: browser, terminals: terminals, privateTab: privateTab)
            }
        }
        .opacity(node.connected ? 1 : 0.65)
        .padding(.horizontal, 13)
        .frame(width: CanvasStyle.folderWidth, height: CanvasStyle.folderHeight, alignment: .leading)
        .modifier(CanvasCard(hovered: hovered, asks: doing == .waiting))
        .onHover { hovered = $0 }
        .help(AppLocalization.format("Double-click to run %@ in %@", defaultAgent.title, node.path))
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    let origin = start ?? CGPoint(x: node.x, y: node.y)
                    start = origin
                    move(CGPoint(x: origin.x + value.translation.width / zoom,
                                 y: origin.y + value.translation.height / zoom))
                }
                .onEnded { _ in
                    start = nil
                    commit()
                }
        )
        .onTapGesture(count: 2) {
            launch(defaultAgent, false)
        }
        .overlay {
            Button(action: toggle) {
                Socket(colour: doing?.cableColour, filled: node.connected)
                    .frame(width: 22, height: 22)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(node.connected ? AppLocalization.text("Disconnect from agent") : AppLocalization.text("Connect to agent"))
            .accessibilityLabel(node.connected ? AppLocalization.text("Disconnect from agent") : AppLocalization.text("Connect to agent"))
            .offset(x: node.folderPort.x, y: node.folderPort.y)
        }
        .contextMenu {
            Button(AppLocalization.format("Run %@ here (main agent)", defaultAgent.title)) {
                launch(defaultAgent, false)
            }
            Divider()
            ForEach(CanvasAgent.offered, id: \.self) { kind in
                Button(AppLocalization.format("Run %@ here", kind.title)) {
                    launch(kind, false)
                }
            }
            Menu(AppLocalization.text("Run another here")) {
                ForEach(CanvasAgent.offered, id: \.self) { kind in
                    Button(kind.title) { launch(kind, true) }
                }
            }
            Divider()
            Button(AppLocalization.text(node.connected ? "Disconnect from agent" : "Connect to agent"), action: toggle)
            if let browser {
                Button(AppLocalization.text("Open Terminal Here")) { browser.newTerminalTab(in: node.path, shy: privateTab) }
                if repository != nil, !privateTab { Button(AppLocalization.text("View Changes"), action: showChanges) }
            }
            Button(AppLocalization.text("Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: node.path)])
            }
            Divider()
            Button(AppLocalization.text("Remove from canvas"), role: .destructive, action: remove)
        }
    }
}

/// How many files changed, and the way to what changed in them.
private struct ChangesBadge: View {
    let count: Int
    /// Nil where there is no page to open: a private canvas's.
    let open: (() -> Void)?
    @State private var hovered = false

    var body: some View {
        Button { open?() } label: {
            Text(verbatim: "\(count)")
                .font(.system(size: 9.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary.opacity(hovered ? 1 : 0.8))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.primary.opacity(hovered ? 0.22 : 0.10), in: Capsule())
                // Larger to hit than to look at.
                .padding(4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-4)
        .fixedSize()
        .disabled(open == nil)
        .onHover { hovered = $0 && open != nil }
        .help(AppLocalization.format("%@ changed", count) + (open == nil ? "" : ". " + AppLocalization.text("View Changes")))
        .accessibilityLabel(AppLocalization.text("View Changes"))
    }
}

private struct CanvasAgentLinks: View {
    @ObservedObject var browser: Browser
    let terminals: [String: String]
    let privateTab: Bool

    var body: some View {
        let open = CanvasAgent.slots(in: terminals).compactMap { slot in
            browser.tabs.first { $0.shy == privateTab && $0.terminal?.name == slot.name }.map { (slot: slot, tab: $0) }
        }
        // The box has room for two names; the rest are in the sidebar,
        // under the canvas.
        if !open.isEmpty {
            HStack(spacing: 5) {
                ForEach(open.prefix(2), id: \.slot.name) { slot, tab in
                    if let session = tab.terminal {
                        CanvasAgentLink(session: session, title: slot.label) { browser.focusPane(tab) }
                    }
                }
                if open.count > 2 {
                    Text(verbatim: "+\(open.count - 2)").foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 10.5, weight: .medium))
            .lineLimit(1)
        }
    }
}

private struct CanvasAgentLink: View {
    @ObservedObject var session: TerminalSession
    let title: String
    let focus: () -> Void
    private var ended: Bool { !session.isRunning || session.agentRunning == false }
    private var status: String {
        if ended { return AppLocalization.text("Ended") }
        if let activity = session.activity { return activity.title }
        // Running, and nothing heard since x opened.
        return session.agentRunning == true ? AppLocalization.text("Active") : AppLocalization.text("Status unknown")
    }
    private var colour: Color {
        guard !ended else { return .gray }
        return session.activity?.colour ?? (session.agentRunning == true ? .green.opacity(0.5) : .gray)
    }
    private var waiting: Bool { !ended && session.activity == .waiting }
    @State private var hovered = false

    var body: some View {
        Button(action: focus) {
            HStack(spacing: 4) {
                // Told apart without the colour too: a question is a shape.
                if waiting {
                    Image(systemName: "questionmark.circle.fill").font(.system(size: 10)).foregroundStyle(colour)
                } else {
                    Circle().fill(colour).frame(width: 5.5, height: 5.5)
                }
                Text(title)
            }
            .padding(.horizontal, 7)
            .frame(height: 19)
            .background(waiting ? AnyShapeStyle(Color.orange.opacity(0.17)) : AnyShapeStyle(.primary.opacity(hovered ? 0.13 : 0.065)), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(AppLocalization.format("%@: %@. Open terminal", title, status))
        .accessibilityLabel(AppLocalization.format("%@: %@. Open terminal", title, status))
        // Once: after that tmux says each change itself (TmuxTurnObserver).
        .task(id: session.name) { await session.refreshAgentStatus() }
    }
}
