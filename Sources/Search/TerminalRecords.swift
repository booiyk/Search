import Foundation

/// What a terminal session was, kept on disk under its tmux name. tmux keeps
/// a shell alive through a quit but not through a restart of the Mac: what
/// comes back then is a new session under the old name, and this is how it
/// starts in the folder it stood in and offers the agent's conversation again.
///
/// Folder, agent, the conversation's id and what the agent was last doing
/// only: never what was typed or shown. Private terminals are never written here.
struct TerminalRecord: Codable, Equatable {
    var directory: String
    /// The agent at work when last heard of; nil for a plain shell.
    var agent: CanvasAgent?
    /// Claude's id for the conversation, to come back to that very one.
    var conversation: String?
    /// What it last said it was doing, for x opened again while it lives on.
    var activity: AgentActivity?
}

@MainActor
enum TerminalRecords {
    static var file: URL { Store.file("terminals.json") }
    private static var kept: [String: TerminalRecord] = {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: TerminalRecord].self, from: data)) ?? [:]
    }()

    static var folders: Set<String> { Set(kept.values.map(\.directory)) }

    static subscript(name: String) -> TerminalRecord? { kept[name] }

    static func keep(_ record: TerminalRecord, for name: String) {
        guard kept[name] != record else { return }
        kept[name] = record
        write()
    }

    static func forget(_ names: Set<String>) {
        guard names.contains(where: { kept[$0] != nil }) else { return }
        for name in names { kept[name] = nil }
        write()
    }

    private static func write() {
        let now = kept
        Disk.write(file) { try? JSONEncoder().encode(now) }
    }
}
