import Foundation

/// Where a canvas folder's repository stands: its branch, and how much in it
/// isn't committed. Read only; nothing here changes a repository.
struct FolderGit: Equatable {
    /// The branch, or the short commit with none checked out.
    var branch: String
    var changed = 0
    var ahead = 0
    var behind = 0

    /// Not /usr/bin/git: with no developer tools installed, that one puts up
    /// macOS's question about installing them.
    nonisolated static let tool: String? = [
        "/opt/homebrew/bin/git", "/usr/local/bin/git", "/Library/Developer/CommandLineTools/usr/bin/git",
        "/Applications/Xcode.app/Contents/Developer/usr/bin/git",
    ].first { FileManager.default.isExecutableFile(atPath: $0) }

    /// Nil for a folder in no repository, or with no git on this Mac.
    static func read(_ folder: String) async -> FolderGit? {
        guard let said = await run(["status", "--porcelain=v2", "--branch", "--ignore-submodules=dirty"], in: folder),
              said.status == 0 else { return nil }
        return parse(String(decoding: said.data, as: UTF8.self))
    }

    /// What git answers in FOLDER, and nothing typed to it. At most `most`
    /// bytes: past them it is ended there.
    static func run(_ words: [String], in folder: String, most: Int = .max) async -> (status: Int32, data: Data, cut: Bool)? {
        guard let tool else { return nil }
        return await withCheckedContinuation { reply in
            DispatchQueue.global(qos: .utility).async {
                let process = Process(), output = Pipe()
                process.executableURL = URL(fileURLWithPath: tool)
                // No lock taken, so an agent's own git never finds it in the
                // way, and no monitor the repository's settings name is run.
                process.arguments = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-C", folder] + words
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                guard (try? process.run()) != nil else { return reply.resume(returning: nil) }
                let reader = output.fileHandleForReading
                var data = Data()
                while data.count < most, let more = try? reader.read(upToCount: min(1 << 16, most - data.count)), !more.isEmpty { data.append(more) }
                let cut = data.count >= most
                if cut { process.terminate() }
                process.waitUntilExit()
                reply.resume(returning: (process.terminationStatus, data, cut))
            }
        }
    }

    nonisolated static func parse(_ text: String) -> FolderGit? {
        var branch: String?, commit = "", found = FolderGit(branch: "")
        for line in text.split(separator: "\n") {
            guard line.hasPrefix("# ") else { found.changed += 1; continue }
            let words = line.split(separator: " ")
            guard words.count >= 3 else { continue }
            switch words[1] {
            case "branch.oid": commit = String(words[2].prefix(7))
            case "branch.head": branch = words[2] == "(detached)" ? commit : String(words[2])
            case "branch.ab" where words.count == 4:
                found.ahead = abs(Int(words[2]) ?? 0)
                found.behind = abs(Int(words[3]) ?? 0)
            default: break
            }
        }
        guard let branch, !branch.isEmpty else { return nil }
        found.branch = branch
        return found
    }

    /// "↑1 ↓2": commits its remote hasn't, and those it hasn't.
    var away: String {
        [ahead > 0 ? "↑\(ahead)" : nil, behind > 0 ? "↓\(behind)" : nil].compactMap { $0 }.joined(separator: " ")
    }

    /// "main · 3 changed · ↑1 ↓2"
    var line: String {
        var parts = [branch]
        if changed > 0 { parts.append(AppLocalization.format("%@ changed", changed)) }
        if !away.isEmpty { parts.append(away) }
        return parts.joined(separator: " · ")
    }
}
