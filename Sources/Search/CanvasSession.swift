import AppKit
import SwiftUI

/// x: kanvas agen. Satu kotak agen di tengah, kotak-kotak folder di
/// sekelilingnya, dihubungkan dengan garis. Tahap 1: folder bisa ditambah,
/// digeser, dihapus, disambung atau diputus, dan posisinya disimpan.
/// Agennya belum bekerja.

struct CanvasNode: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var path: String
    /// Jarak dari titik tengah kanvas, di mana agen berada.
    var x: Double
    var y: Double
    /// Tersambung ke agen di tengah (digambar sebagai garis).
    var connected = true
}

private struct CanvasFile: Codable {
    var folders: [CanvasNode] = []
}

@MainActor
final class CanvasSession: ObservableObject {
    /// Nama berkas simpanannya. Sama setelah aplikasi dibuka lagi.
    let id: String
    @Published private(set) var folders: [CanvasNode] = []
    private let file: URL

    init(id: String? = nil) {
        let key = id ?? String(UUID().uuidString.prefix(8)).lowercased()
        self.id = key
        file = CanvasSession.directory().appendingPathComponent("canvas-\(key).json")
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(CanvasFile.self, from: data) {
            folders = saved.folders
        }
    }

    private static func directory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("x", isDirectory: true)
            .appendingPathComponent("canvas", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func save() {
        guard let data = try? JSONEncoder().encode(CanvasFile(folders: folders)) else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// Dialog pemilih folder bawaan macOS: x hanya tahu folder yang kamu pilih.
    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Tambah"
        panel.message = "Pilih folder untuk ditambahkan ke kanvas"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !folders.contains(where: { $0.path == url.path }) {
            // Tersebar melingkar di sekitar agen, tidak bertumpuk.
            let angle = Double(folders.count) * 2.399963
            let radius = 210.0 + Double(folders.count) * 10.0
            folders.append(CanvasNode(name: url.lastPathComponent, path: url.path,
                                      x: cos(angle) * radius, y: sin(angle) * radius))
        }
        save()
    }

    func move(_ id: UUID, to point: CGPoint) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].x = Double(point.x)
        folders[index].y = Double(point.y)
    }

    func toggleConnection(_ id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].connected.toggle()
        save()
    }

    func remove(_ id: UUID) {
        folders.removeAll { $0.id == id }
        save()
    }
}

// MARK: - tampilan

struct CanvasTabView: View {
    @ObservedObject var session: CanvasSession
    /// Dipanggil saat sebuah folder diminta menjalankan agen: folder, perintah, judul tab.
    var onLaunch: (String, String, String) -> Void = { _, _, _ in }

    var body: some View {
        GeometryReader { proxy in
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            ZStack {
                Path { path in
                    for node in session.folders where node.connected {
                        path.move(to: center)
                        path.addLine(to: CGPoint(x: center.x + node.x, y: center.y + node.y))
                    }
                }
                .stroke(Color.white.opacity(0.28), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))

                BrainBox().position(center)

                ForEach(session.folders) { node in
                    FolderBox(
                        node: node,
                        move: { session.move(node.id, to: $0) },
                        commit: { session.save() },
                        toggle: { session.toggleConnection(node.id) },
                        remove: { session.remove(node.id) },
                        launch: { command, label in onLaunch(node.path, command, label) }
                    )
                    .position(x: center.x + node.x, y: center.y + node.y)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .overlay(alignment: .topLeading) {
            Button { session.addFolder() } label: {
                Label("Tambah folder", systemImage: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .padding(14)
        }
        .overlay(alignment: .bottom) {
            if session.folders.isEmpty {
                Text("Tambahkan folder, lalu geser ke mana saja.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .padding(.bottom, 28)
            }
        }
        .background(Color.black)
    }
}

private struct BrainBox: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "brain.head.profile").font(.system(size: 26))
            Text("Agen").font(.system(size: 13, weight: .semibold))
            Text("segera hadir").font(.system(size: 10)).opacity(0.55)
        }
        .foregroundStyle(.white)
        .frame(width: 124, height: 106)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.35), lineWidth: 1.2))
    }
}

private struct FolderBox: View {
    let node: CanvasNode
    let move: (CGPoint) -> Void
    let commit: () -> Void
    let toggle: () -> Void
    let remove: () -> Void
    let launch: (String, String) -> Void
    @State private var start: CGPoint?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                Text(node.name).lineLimit(1)
            }
            .font(.system(size: 13, weight: .medium))
            Text((node.path as NSString).abbreviatingWithTildeInPath)
                .font(.system(size: 10))
                .foregroundStyle(Color.white.opacity(0.5))
                .lineLimit(1)
                .truncationMode(.head)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(width: 172, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(node.connected ? 0.10 : 0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(node.connected ? 0.28 : 0.12), lineWidth: 1))
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    let origin = start ?? CGPoint(x: node.x, y: node.y)
                    start = origin
                    move(CGPoint(x: origin.x + value.translation.width, y: origin.y + value.translation.height))
                }
                .onEnded { _ in
                    start = nil
                    commit()
                }
        )
        .contextMenu {
            Button("Jalankan Codex di sini") { launch("codex", node.name + " · Codex") }
            Button("Jalankan Claude Code di sini") { launch("claude", node.name + " · Claude") }
            Button("Jalankan OpenCode di sini") { launch("opencode", node.name + " · OpenCode") }
            Divider()
            Button(node.connected ? "Putuskan dari agen" : "Sambungkan ke agen", action: toggle)
            Button("Tampilkan di Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: node.path)])
            }
            Divider()
            Button("Hapus dari kanvas", role: .destructive, action: remove)
        }
    }
}
