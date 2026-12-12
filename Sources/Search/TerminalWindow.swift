import AppKit
import SwiftTerm

/// agebrowser: a terminal in a window of its own, on SwiftTerm.
/// One file, so the library can be swapped later without touching the rest.
/// The shell lives in a tmux session of its own (socket "agebrowser"), so it
/// outlives the window and the app: quit, open again, and it is still there.
@MainActor
final class TerminalWindow: NSObject, NSWindowDelegate, LocalProcessTerminalViewDelegate {
    private static var all: [TerminalWindow] = []

    private static let tmuxPath: String? = [
        "/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux",
    ].first { FileManager.default.isExecutableFile(atPath: $0) }

    private let window: NSWindow
    private let terminal: LocalProcessTerminalView

    static func openNew() {
        let made = TerminalWindow()
        all.append(made)
        made.window.makeKeyAndOrderFront(nil)
    }

    private override init() {
        terminal = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 820, height: 520))
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        super.init()
        window.title = "Terminal"
        window.contentView = terminal
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        terminal.processDelegate = self
        if let tmux = TerminalWindow.tmuxPath {
            terminal.startProcess(executable: tmux, args: [
                "-L", "agebrowser", "new-session", "-A", "-s", "main",
                ";", "set-option", "status", "off",
                ";", "set-option", "mouse", "on",
            ])
        } else {
            let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
            terminal.startProcess(executable: shell, args: ["-l"])
        }
    }

    // MARK: window
    func windowWillClose(_ notification: Notification) {
        // Ends this window's tmux client; the session itself stays.
        terminal.process.terminate()
        TerminalWindow.all.removeAll { $0 === self }
    }

    // MARK: LocalProcessTerminalViewDelegate
    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) { window.title = title }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) { window.close() }
}
