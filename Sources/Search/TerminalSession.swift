import AppKit
import SwiftTerm
import SwiftUI

/// agebrowser: satu sesi terminal yang hidup di dalam sebuah Tab.
/// Shell tetap berjalan selama sesi ini ada, walau tab-nya tidak sedang
/// ditampilkan. Shell baru dihentikan lewat terminate().
@MainActor
final class TerminalSession: NSObject, ObservableObject, LocalProcessTerminalViewDelegate {
    let view: LocalProcessTerminalView

    @Published private(set) var title = ""
    @Published private(set) var isRunning = true

    override init() {
        view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 820, height: 520))
        super.init()
        view.processDelegate = self
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        view.startProcess(executable: shell, args: ["-l"], currentDirectory: NSHomeDirectory())
    }

    /// Dihentikan saat tab ditutup.
    func terminate() {
        guard isRunning else { return }
        isRunning = false
        view.process.terminate()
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
