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

    var title: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude Code"
        case .opencode: return "OpenCode"
        }
    }

    /// Terminal sudah masuk ke folder pilihan sebelum perintah ini dijalankan.
    var command: String { self == .codex ? #"codex --cd "$PWD""# : rawValue }

    /// Nama pendek di judul tab.
    var tabLabel: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude"
        case .opencode: return "OpenCode"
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
}

// MARK: - gaya

private enum CanvasStyle {
    /// Urutan warna mengikuti indeks yang disimpan bersama folder.
    static let palette: [Color] = [
        Color(red: 0.00, green: 0.84, blue: 0.64), // hijau tosca
        Color(red: 0.78, green: 0.63, blue: 0.86), // ungu muda
        Color(red: 0.99, green: 0.65, blue: 0.25), // oranye
        Color(red: 0.40, green: 0.65, blue: 1.00), // biru
        Color(red: 0.95, green: 0.45, blue: 0.55), // merah muda
        Color(red: 0.95, green: 0.85, blue: 0.35), // kuning
        Color(red: 0.55, green: 0.85, blue: 0.40), // hijau muda
        Color(red: 0.60, green: 0.60, blue: 0.95), // nila
    ]

    static let cornerRadius: CGFloat = 19
    static let headerHeight: CGFloat = 54
    static let bodyPad: CGFloat = 7
    static let rowHeight: CGFloat = 27
    static let socketSize: CGFloat = 10
    static let folderWidth: CGFloat = 192
    static let folderHeight: CGFloat = 78
    static let agentWidth: CGFloat = 188
    /// Jarak baris pertama di node agen dari sisi atas node.
    static var agentRowsTop: CGFloat { headerHeight + bodyPad }
    static func agentHeight(rows: Int) -> CGFloat {
        agentRowsTop + CGFloat(max(rows, 1)) * rowHeight + bodyPad
    }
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

    static let zoomLimits: ClosedRange<CGFloat> = 0.4...2.5
    private let file: URL?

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
        guard let file else { return }
        let snapshot = CanvasFile(folders: folders, agent: agent.rawValue, zoom: Double(zoom),
                                  agentX: Double(agentOffset.x), agentY: Double(agentOffset.y))
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: file, options: .atomic)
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
        for url in panel.urls where !folders.contains(where: { $0.path == url.path }) {
            // Tersebar melingkar di sekitar agen, tidak bertumpuk.
            let angle = Double(folders.count) * 2.399963
            let radius = 210.0 + Double(folders.count) * 10.0
            folders.append(CanvasNode(name: url.lastPathComponent, path: url.path,
                                      x: cos(angle) * radius, y: sin(angle) * radius))
            assignColors()
        }
        save()
    }

    func move(_ id: UUID, to point: CGPoint) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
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
    func moveAgent(to point: CGPoint) { agentOffset = point }

    func commitAgent() { save() }

    func toggleConnection(_ id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].connected.toggle()
        save()
    }

    func setAgent(_ kind: CanvasAgent) {
        agent = kind
        save()
    }

    func remove(_ id: UUID) {
        folders.removeAll { $0.id == id }
        save()
    }

    @discardableResult
    func launch(_ node: CanvasNode, agent: CanvasAgent, in browser: Browser, privateTab: Bool = false) async -> Tab? {
        var isFolder: ObjCBool = false
        guard node.path.hasPrefix("/"), FileManager.default.fileExists(atPath: node.path, isDirectory: &isFolder),
              isFolder.boolValue, FileManager.default.isExecutableFile(atPath: node.path) else {
            browser.announce(AppLocalization.format("The folder %@ could not be opened. Check its location and permissions.", node.name))
            return nil
        }
        if let name = terminalNames(for: node, privateTab: privateTab)[agent.rawValue] {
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
        let tab = browser.startAgent(in: node.path, command: agent.command, label: node.name + " · " + agent.tabLabel, shy: privateTab)
        if let index = folders.firstIndex(where: { $0.id == node.id }), let name = tab.terminal?.name {
            if privateTab {
                if privateTerminals[node.id] == nil { privateTerminals[node.id] = [:] }
                privateTerminals[node.id]?[agent.rawValue] = name
            } else {
                if folders[index].terminals == nil { folders[index].terminals = [:] }
                folders[index].terminals?[agent.rawValue] = name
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

    func isDetached(_ name: String, in node: CanvasNode) -> Bool {
        folders.first(where: { $0.id == node.id })?.detached?.contains(name) == true
    }
}

// MARK: - tampilan

struct CanvasTabView: View {
    @ObservedObject var session: CanvasSession
    var browser: Browser?
    var privateTab = false
    /// The zoom a pinch started from, while it runs.
    @State private var magnifyBase: CGFloat?

    var body: some View {
        ZStack {
            CanvasBackground()
            if session.folders.isEmpty {
                GeometryReader { proxy in
                    ScrollView {
                        CanvasWelcome(session: session, compact: proxy.size.height < 320 || proxy.size.width < 290)
                            .padding(12)
                            .frame(maxWidth: .infinity)
                    }
                    .defaultScrollAnchor(.center)
                    .scrollBounceBehavior(.basedOnSize)
                }
            } else {
                // Urutkan baris dari atas ke bawah untuk mengurangi persilangan garis.
                let connected = session.folders.filter(\.connected).sorted { $0.y < $1.y }
                GeometryReader { proxy in
                    let area = boardArea(in: proxy.size, rows: connected.count)
                    ScrollView([.horizontal, .vertical]) {
                        board(center: CGPoint(x: -area.minX, y: -area.minY), connected: connected)
                            .frame(width: area.width * session.zoom, height: area.height * session.zoom)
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
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 12) {
                        Button(action: session.addFolder) {
                            Label(AppLocalization.text("Add folder"), systemImage: "plus")
                                .font(.system(size: 13, weight: .medium))
                                .frame(height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                Divider().frame(height: 15)
                                Text(AppLocalization.format("%@ connected", connected.count))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            EmptyView()
                        }
                        Divider().frame(height: 15)
                        Button(action: { session.zoomBy(0.8) }) {
                            Image(systemName: "minus.magnifyingglass")
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(session.zoom <= CanvasSession.zoomLimits.lowerBound)
                        .help(AppLocalization.text("Zoom canvas out"))
                        Button(action: session.resetZoom) {
                            Text("\(Int((session.zoom * 100).rounded()))%")
                                .font(.system(size: 12))
                                .frame(width: 38)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(session.zoom == 1)
                        .help(AppLocalization.text("Reset canvas zoom"))
                        Button(action: { session.zoomBy(1.25) }) {
                            Image(systemName: "plus.magnifyingglass")
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(session.zoom >= CanvasSession.zoomLimits.upperBound)
                        .help(AppLocalization.text("Zoom canvas in"))
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 15)
                    .modifier(CanvasGlass(radius: 17))
                    .padding(14)
                }
            }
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
        area.origin.y -= 48
        area.size.height += 48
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
        return ZStack {
            ForEach(Array(connected.enumerated()), id: \.element.id) { index, node in
                let side = (node.x - session.agentOffset.x) < 0 ? CGFloat(-1) : 1
                let row = CanvasStyle.rowHeight * (CGFloat(index) + 0.5)
                let from = scaled(CGPoint(x: agentCenter.x + side * CanvasStyle.agentWidth / 2,
                                          y: top + session.agentOffset.y + CanvasStyle.agentRowsTop + row))
                let port = node.folderPort
                let to = scaled(CGPoint(x: center.x + node.x + port.x, y: center.y + node.y + port.y))
                let bend = min(80, max(10, abs(to.x - from.x) * 0.5))
                Path { path in
                    path.move(to: from)
                    let turn = port.y == 0 ? CGPoint(x: to.x + (port.x < 0 ? -bend : bend), y: to.y)
                                           : CGPoint(x: to.x, y: (from.y + to.y) / 2)
                    path.addCurve(to: to, control1: CGPoint(x: from.x + side * bend, y: from.y),
                                  control2: turn)
                }
                .stroke(session.color(for: node).opacity(0.8), lineWidth: max(1.5, 2 * zoom))
                .allowsHitTesting(false)
            }

            AgentBox(session: session, rows: connected, zoom: zoom)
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
                    move: { session.move(node.id, to: $0) },
                    commit: { session.save() },
                    toggle: { session.toggleConnection(node.id) },
                    remove: { session.remove(node.id) },
                    launch: { agent in
                        if let browser {
                            Task { await session.launch(node, agent: agent, in: browser, privateTab: privateTab) }
                        }
                    }
                )
                .scaleEffect(zoom)
                .position(scaled(CGPoint(x: center.x + node.x, y: center.y + node.y)))
            }
        }
    }
}

private struct CanvasBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            Palette.frame
            RadialGradient(colors: [.cyan.opacity(dark ? 0.12 : 0.13), .clear],
                           center: UnitPoint(x: 0.3, y: 0.32), startRadius: 0, endRadius: 500)
            RadialGradient(colors: [.indigo.opacity(dark ? 0.2 : 0.14), .clear],
                           center: UnitPoint(x: 0.67, y: 0.68), startRadius: 0, endRadius: 540)
            Canvas { context, size in
                var dots = Path()
                for y in stride(from: 12, to: size.height, by: 14) {
                    for x in stride(from: 12, to: size.width, by: 14) {
                        dots.addEllipse(in: CGRect(x: x, y: y, width: 1.5, height: 1.5))
                    }
                }
                context.fill(dots, with: .color(.primary.opacity(dark ? 0.12 : 0.1)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct CanvasGlass: ViewModifier {
    var radius = CanvasStyle.cornerRadius
    var hovered = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        content
            .background {
                PanelGround(glassy: !solid, style: .liquid, cornerRadius: radius)
                    .overlay(shape.fill(LinearGradient(
                        colors: [.white.opacity(dark ? 0.095 : 0.38), .white.opacity(dark ? 0.025 : 0.1)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .overlay(shape.strokeBorder(hovered ? Color.accentColor.opacity(0.75) :
                                                Color.white.opacity(dark ? 0.18 : 0.65), lineWidth: 1))
                    .shadow(color: .black.opacity(dark ? 0.24 : 0.09), radius: hovered ? 16 : 10, y: 5)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovered)
                    .allowsHitTesting(false)
            }
            .contentShape(shape)
    }
}

private struct AgentIcon: View {
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Image(systemName: "chevron.left.forwardslash.chevron.right")
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [.cyan, .blue, .indigo], startPoint: .topLeading,
                                       endPoint: .bottomTrailing), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .shadow(color: .blue.opacity(0.24), radius: size * 0.16, y: size * 0.08)
            .accessibilityHidden(true)
    }
}

private struct CanvasWelcome: View {
    @ObservedObject var session: CanvasSession
    let compact: Bool

    var body: some View {
        VStack(spacing: 0) {
            if compact {
                HStack {
                    AgentIcon(size: 29)
                    Text(AppLocalization.text("Agent Canvas")).font(.headline)
                }
            } else {
                AgentIcon(size: 54)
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
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(Color(red: 0.03, green: 0.4, blue: 0.9).gradient, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.22)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 10)
        }
        .padding(compact ? 16 : 24)
        .frame(maxWidth: 326)
        .modifier(CanvasGlass(radius: 28))
        .contextMenu { AgentChoices(session: session) }
    }
}

private struct AgentChoices: View {
    @ObservedObject var session: CanvasSession

    var body: some View {
        ForEach(CanvasAgent.allCases, id: \.self) { kind in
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

    var body: some View {
        Menu {
            AgentChoices(session: session)
        } label: {
            HStack(spacing: 6) {
                Text(session.agent.title).font(.system(size: 13, weight: .semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 26)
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

private struct Socket: View {
    let color: Color
    var filled = true

    var body: some View {
        Circle()
            .fill(filled ? color : Palette.ground)
            .overlay(Circle().strokeBorder(filled ? Palette.ground : color, lineWidth: 1.5))
            .frame(width: CanvasStyle.socketSize, height: CanvasStyle.socketSize)
    }
}

private struct AgentBox: View {
    @ObservedObject var session: CanvasSession
    let rows: [CanvasNode]
    var zoom: CGFloat = 1
    @State private var dragStart: CGPoint?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                AgentIcon(size: 32)
                CanvasAgentMenu(session: session)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(height: CanvasStyle.headerHeight)
            .overlay(alignment: .bottom) { Divider().padding(.horizontal, 12) }

            VStack(spacing: 0) {
                if rows.isEmpty {
                    Text(AppLocalization.text("No connections yet"))
                        .foregroundStyle(.secondary)
                        .frame(height: CanvasStyle.rowHeight)
                } else {
                    ForEach(rows) { node in
                        HStack(spacing: 7) {
                            Image(systemName: "folder").foregroundStyle(.secondary)
                            Text(node.name).lineLimit(1)
                        }
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: CanvasStyle.rowHeight)
                        .overlay(alignment: (node.x - session.agentOffset.x) < 0 ? .leading : .trailing) {
                            Socket(color: session.color(for: node))
                                .offset(x: ((node.x - session.agentOffset.x) < 0 ? -1 : 1) * CanvasStyle.socketSize / 2)
                        }
                    }
                }
            }
            .font(.system(size: 12))
            .padding(.vertical, CanvasStyle.bodyPad)
        }
        .frame(width: CanvasStyle.agentWidth)
        .modifier(CanvasGlass())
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
                    session.commitAgent()
                }
        )
        .help(AppLocalization.text("Drag to move the agent on the canvas"))
        .contextMenu { AgentChoices(session: session) }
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
    let move: (CGPoint) -> Void
    let commit: () -> Void
    let toggle: () -> Void
    let remove: () -> Void
    let launch: (CanvasAgent) -> Void
    @State private var start: CGPoint?
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 9) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(LinearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom))
                    .opacity(node.connected ? 1 : 0.55)
                VStack(alignment: .leading, spacing: 3) {
                    Text(node.name)
                        .font(.system(size: 13, weight: .semibold))
                    Text((node.path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .truncationMode(.head)
                }
                .lineLimit(1)
            }
            if let browser, !terminals.isEmpty {
                HStack(spacing: 2) {
                    CanvasAgentLinks(browser: browser, terminals: terminals, privateTab: privateTab)
                }
                .font(.system(size: 10, weight: .medium))
            }
        }
        .padding(.horizontal, 14)
        .frame(width: CanvasStyle.folderWidth, height: CanvasStyle.folderHeight, alignment: .leading)
        .modifier(CanvasGlass(hovered: hovered))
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
            launch(defaultAgent)
        }
        .overlay {
            Button(action: toggle) {
                Socket(color: accent, filled: node.connected)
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
                launch(defaultAgent)
            }
            Divider()
            ForEach(CanvasAgent.allCases, id: \.self) { kind in
                Button(AppLocalization.format("Run %@ here", kind.title)) {
                    launch(kind)
                }
            }
            Divider()
            Button(AppLocalization.text(node.connected ? "Disconnect from agent" : "Connect to agent"), action: toggle)
            Button(AppLocalization.text("Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: node.path)])
            }
            Divider()
            Button(AppLocalization.text("Remove from canvas"), role: .destructive, action: remove)
        }
    }
}

private struct CanvasAgentLinks: View {
    @ObservedObject var browser: Browser
    let terminals: [String: String]
    let privateTab: Bool

    var body: some View {
        ForEach(CanvasAgent.allCases, id: \.self) { agent in
            if let name = terminals[agent.rawValue],
               let tab = browser.tabs.first(where: { $0.shy == privateTab && $0.terminal?.name == name }),
               let session = tab.terminal {
                CanvasAgentLink(session: session, title: agent.tabLabel) { browser.focusPane(tab) }
            }
        }
    }
}

private struct CanvasAgentLink: View {
    @ObservedObject var session: TerminalSession
    let title: String
    let focus: () -> Void
    private var running: Bool { session.isRunning && session.agentRunning == true }
    private var status: String {
        !session.isRunning || session.agentRunning == false ? AppLocalization.text("Done") : running ? AppLocalization.text("Active") : AppLocalization.text("Status unknown")
    }

    var body: some View {
        Button(action: focus) {
            HStack(spacing: 3) {
                Circle().fill(running ? Color.green : Color.gray).frame(width: 5, height: 5)
                Text(title)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 4)
            .background(.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
        .help(AppLocalization.format("%@: %@. Open terminal", title, status))
        .accessibilityLabel(AppLocalization.format("%@: %@. Open terminal", title, status))
        .task(id: session.name) {
            while !Task.isCancelled {
                await session.refreshAgentStatus()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }
}
