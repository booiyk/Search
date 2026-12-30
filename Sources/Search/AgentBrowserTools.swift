import Foundation

/// The browser, handed to an agent started here: `search-mcp`, set up for
/// that run alone. Nothing is written to the agent's own settings, and only
/// while Settings › "Let coding agents use Search" is on. It opens no door:
/// the agent still asks in the window the first time it uses it, as one you
/// set up yourself does (AgentControl.swift).
@MainActor
enum AgentBrowserTools {
    private static let folder = TerminalSession.bundled("search-browser", holding: "search-mcp")
    private static var on: Bool { Shared.prefs.agents }

    /// Claude Code takes it as a plugin, so one typed at the prompt has it too.
    static var claudePlugin: String? { on ? folder : nil }

    static var server: String? { on ? folder.map { $0 + "/search-mcp" } : nil }

    /// Codex takes one setting for one run.
    static func codexFlag(_ server: String?) -> String {
        guard let server else { return "" }
        return " -c " + TerminalSession.shellQuote("mcp_servers.search.command=" + quoted(server))
    }

    /// OpenCode reads it from its environment, but only in a server of its
    /// own: the one it shares in the background was started without it.
    static func opencode(_ server: String?) -> (before: String, flag: String) {
        guard let server else { return ("", "") }
        let config = "{\"mcp\":{\"search\":{\"type\":\"local\",\"command\":[" + quoted(server) + "],\"enabled\":true}}}"
        return ("OPENCODE_CONFIG_CONTENT=" + TerminalSession.shellQuote(config) + " ", " --standalone")
    }

    /// A string as JSON and TOML both write it.
    private static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

extension CanvasAgent {
    /// The longest first task: it travels to tmux in one message of 16 KB.
    static let taskLimit = 8000

    /// Whether a task can be handed over as it starts. A command of your own
    /// is run as you wrote it: what it would make of more words isn't known.
    var takesTask: Bool { self != .custom }

    /// The line that starts it, with a first task if there is one.
    @MainActor
    func line(prompt: String? = nil) -> String {
        let server = AgentBrowserTools.server
        let task = prompt.map(TerminalSession.shellQuote)
        switch self {
        case .codex: return command + AgentBrowserTools.codexFlag(server) + (task.map { " -- " + $0 } ?? "")
        case .claude: return command + (task.map { " -- " + $0 } ?? "")
        case .opencode:
            let tools = AgentBrowserTools.opencode(server)
            return tools.before + command + tools.flag + (task.map { " --prompt=" + $0 } ?? "")
        case .custom: return command
        }
    }

    /// The line that goes back to its last conversation in the folder, or to
    /// the very one where its id is known. Nil for a command of your own.
    @MainActor
    func line(resuming conversation: String?) -> String? {
        let server = AgentBrowserTools.server
        switch self {
        case .codex: return "codex resume --last" + AgentBrowserTools.codexFlag(server)
        case .claude: return conversation.map { "claude --resume " + TerminalSession.shellQuote($0) } ?? "claude --continue"
        case .opencode:
            let tools = AgentBrowserTools.opencode(server)
            return tools.before + command + tools.flag + " --continue"
        case .custom: return nil
        }
    }
}
