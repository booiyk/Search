import AppKit
import SwiftTerm
import SwiftUI

/// agebrowser: satu sesi terminal yang hidup di dalam sebuah Tab.
/// Shell berjalan di dalam sesi tmux bernama (server tmux "agebrowser"), jadi
/// ia tetap hidup walau aplikasi ditutup; membuka sesi dengan nama yang sama
/// menyambung ke shell yang sama. Tanpa tmux, jatuh ke zsh biasa.
@MainActor
final class TerminalSession: NSObject, ObservableObject, LocalProcessTerminalViewDelegate {
    let view: LocalProcessTerminalView
    /// Nama sesi tmux. Sama setelah aplikasi dibuka lagi.
    let name: String

    @Published private(set) var title = ""
    @Published private(set) var isRunning = true

    nonisolated static let tmuxPath: String? = [
        "/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux",
    ].first { FileManager.default.isExecutableFile(atPath: $0) }

    init(name: String? = nil) {
        let sessionName = name ?? "t-" + UUID().uuidString.prefix(8).lowercased()
        self.name = sessionName
        view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 820, height: 520))
        super.init()
        view.processDelegate = self
        if let tmux = TerminalSession.tmuxPath {
            view.startProcess(executable: tmux, args: [
                "-L", "agebrowser", "new-session", "-A", "-s", sessionName,
                ";", "set-option", "status", "off",
                ";", "set-option", "mouse", "on",
            ], currentDirectory: NSHomeDirectory())
        } else {
            let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
            view.startProcess(executable: shell, args: ["-l"], currentDirectory: NSHomeDirectory())
        }
    }

    /// Dihentikan saat tab ditutup: shell dan sesi tmux-nya ikut berakhir.
    func terminate() {
        guard isRunning else { return }
        isRunning = false
        view.process.terminate()
        TerminalSession.killSession(name)
    }

    nonisolated static func killSession(_ name: String) {
        guard let tmux = tmuxPath else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmux)
        process.arguments = ["-L", "agebrowser", "kill-session", "-t", name]
        try? process.run()
    }

    // MARK: LocalProcessTerminalViewDelegate
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) { self.title = title }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        isRunning = false
        title = "Terminal (selesai)"
    }
}

/// Menempelkan view terminal sebuah sesi ke tampilan SwiftUI (dipakai Stage).
struct TerminalTabView: NSViewRepresentable {
    let session: TerminalSession

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let view = session.view
        // Keyboard langsung ke terminal begitu tab-nya muncul.
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return view
    }

    func updateNSView(_ view: LocalProcessTerminalView, context: Context) {}
}
