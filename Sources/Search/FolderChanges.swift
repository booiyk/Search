import AppKit
import SwiftUI

/// One file an agent, or you, changed in a repository.
struct ChangedFile: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable { case modified, added, deleted, renamed }
    var path: String
    var old: String?
    var kind: Kind
    /// Lines; nil for a file that isn't text, or isn't in Git yet.
    var added: Int?
    var removed: Int?
    var untracked = false
    var id: String { path }

    var name: String { (path as NSString).lastPathComponent }
    var folder: String { (path as NSString).deletingLastPathComponent }
}

/// One line of a file's changes, as Git tells them.
struct DiffLine: Equatable, Sendable {
    enum Kind: Sendable { case hunk, added, removed, context, note }
    var kind: Kind
    var old: Int?
    var new: Int?
    var text: String
}

struct FileDiff: Equatable, Sendable {
    var lines: [DiffLine] = []
    var binary = false
    /// More than is shown.
    var cut = false
}

/// What changed in a folder's repository: since the last commit, or in it.
/// Read only: no lock is taken, and no program a repository's settings name
/// for showing changes is run.
struct FolderChanges: Equatable, Sendable {
    enum Span: String, CaseIterable, Sendable { case uncommitted, lastCommit }

    struct Commit: Equatable, Sendable {
        var hash: String
        var subject: String
        var date: Date
    }

    var top: String
    var branch: String
    var files: [ChangedFile] = []
    /// Beyond `most`.
    var more = 0
    /// Nil before the first.
    var commit: Commit?

    static let most = 500
    static let mostLines = 3000
    private static let mostBytes = 2_000_000

    private static func git(_ words: [String], in folder: String) async -> (status: Int32, data: Data, cut: Bool) {
        await FolderGit.run(["--literal-pathspecs", "-c", "core.quotePath=false"] + words, in: folder, most: mostBytes) ?? (-1, Data(), false)
    }

    private static func line(_ words: [String], in folder: String) async -> String? {
        let said = await git(words, in: folder)
        guard said.status == 0 else { return nil }
        let text = String(decoding: said.data, as: UTF8.self).trimmingCharacters(in: .newlines)
        return text.isEmpty ? nil : text
    }

    /// From what to what: two trees, or one and the files as they stand.
    private static func ends(_ span: Span, in top: String) async -> [String]? {
        let head = await line(["rev-parse", "--verify", "-q", "HEAD"], in: top)
        // Git knows the empty tree's name without having it.
        func nothing() async -> String? { await line(["hash-object", "-t", "tree", "--stdin"], in: top) }
        switch span {
        case .uncommitted:
            if let head { return [head] }
            return await nothing().map { [$0] }
        case .lastCommit:
            guard let head else { return nil }
            if let before = await line(["rev-parse", "--verify", "-q", "HEAD~1"], in: top) { return [before, head] }
            return await nothing().map { [$0, head] }
        }
    }

    private static let plain = ["--no-ext-diff", "--no-textconv", "--no-color", "--ignore-submodules=dirty", "-M"]

    /// Nil for a folder in no repository, or one that is gone.
    static func read(_ folder: String, _ span: Span) async -> FolderChanges? {
        guard let top = await line(["rev-parse", "--show-toplevel"], in: folder) else { return nil }
        async let standing = git(["status", "--porcelain=v2", "--branch", "--untracked-files=no", "--ignore-submodules=dirty"], in: top)
        async let last = line(["log", "-1", "--no-show-signature", "--format=%h%x09%ct%x09%s"], in: top)
        var found = FolderChanges(top: top, branch: FolderGit.parse(String(decoding: await standing.data, as: UTF8.self))?.branch ?? "")
        if let said = await last?.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false), said.count == 3 {
            found.commit = Commit(hash: String(said[0]), subject: String(said[2]), date: Date(timeIntervalSince1970: TimeInterval(said[1]) ?? 0))
        }
        guard let ends = await ends(span, in: top) else { return found }
        async let names = git(["diff", "--name-status", "-z"] + plain + ends + ["--"], in: top)
        async let counts = git(["diff", "--numstat", "-z"] + plain + ends + ["--"], in: top)
        var files = parse(names: await names.data, counts: await counts.data)
        if span == .uncommitted {
            let new = await git(["ls-files", "--others", "--exclude-standard", "-z"], in: top).data
            files += new.split(separator: 0).map { ChangedFile(path: String(decoding: $0, as: UTF8.self), kind: .added, untracked: true) }
        }
        files.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        found.more = max(0, files.count - most)
        found.files = Array(files.prefix(most))
        return found
    }

    /// `git diff --name-status -z` and `--numstat -z`: a name in each ends
    /// with a zero, and may hold anything else.
    static func parse(names: Data, counts: Data) -> [ChangedFile] {
        func fields(_ data: Data) -> [String] {
            data.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        }
        var lines: [String: (Int?, Int?)] = [:]
        let said = fields(counts)
        var at = 0
        while at < said.count {
            let parts = said[at].split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3 else { at += 1; continue }
            // A renamed one: the name is empty, then the old and the new.
            let renamed = parts[2].isEmpty
            guard !renamed || at + 2 < said.count else { break }
            lines[renamed ? said[at + 2] : String(parts[2])] = (Int(parts[0]), Int(parts[1]))
            at += renamed ? 3 : 1
        }
        var files: [ChangedFile] = []
        let words = fields(names)
        at = 0
        while at + 1 < words.count {
            let letter = words[at].first
            let moved = letter == "R" || letter == "C"
            guard !moved || at + 2 < words.count else { break }
            let path = words[at + (moved ? 2 : 1)]
            let kind: ChangedFile.Kind = switch letter { case "A", "C": .added; case "D": .deleted; case "R": .renamed; default: .modified }
            files.append(ChangedFile(path: path, old: letter == "R" ? words[at + 1] : nil, kind: kind, added: lines[path]?.0, removed: lines[path]?.1))
            at += moved ? 3 : 2
        }
        return files
    }

    static func diff(of file: ChangedFile, _ span: Span, in top: String) async -> FileDiff {
        let said: (status: Int32, data: Data, cut: Bool)
        if file.untracked {
            // Not in Git yet: against nothing at all.
            said = await git(["diff", "--no-index", "--no-ext-diff", "--no-textconv", "--no-color", "--", "/dev/null", file.path], in: top)
        } else {
            guard let ends = await ends(span, in: top) else { return FileDiff() }
            said = await git(["diff"] + plain + ends + ["--"] + [file.old, file.path].compactMap { $0 }, in: top)
        }
        var diff = parse(diff: String(decoding: said.data, as: UTF8.self))
        if said.cut { diff.cut = true }
        return diff
    }

    static func parse(diff text: String) -> FileDiff {
        var found = FileDiff(), old = 0, new = 0, inside = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if found.lines.count >= mostLines { found.cut = true; break }
            if line.hasPrefix("@@") {
                // "@@ -12,7 +12,9 @@ where it is"
                let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: false)
                guard parts.count >= 4 else { continue }
                func first(_ range: Substring) -> Int { Int(range.dropFirst().split(separator: ",").first ?? "") ?? 0 }
                old = first(parts[1])
                new = first(parts[2])
                inside = true
                found.lines.append(DiffLine(kind: .hunk, text: parts.count > 4 ? String(parts[4]) : ""))
                continue
            }
            guard inside else {
                if line.hasPrefix("Binary files ") || line.hasPrefix("GIT binary patch") { found.binary = true }
                continue
            }
            let rest = String(line.dropFirst()).replacingOccurrences(of: "\t", with: "    ").replacingOccurrences(of: "\r", with: "")
            switch line.first {
            case "+": found.lines.append(DiffLine(kind: .added, new: new, text: rest)); new += 1
            case "-": found.lines.append(DiffLine(kind: .removed, old: old, text: rest)); old += 1
            case " ": found.lines.append(DiffLine(kind: .context, old: old, new: new, text: rest)); old += 1; new += 1
            case "\\": found.lines.append(DiffLine(kind: .note, text: AppLocalization.text("No newline at the end of the file")))
            default: inside = false
            }
        }
        return found
    }

    /// Only a folder you put an agent or a terminal in is ever read: Git runs
    /// what a repository says for some of its files, and an address can name
    /// any folder there is.
    @MainActor static func knows(_ folder: String) -> Bool {
        CanvasSession.folders().contains(folder) || TerminalSession.folders.contains(folder)
    }
}

// MARK: - the page

/// search://changes/<folder>: the files changed, and what in each.
struct ChangesPanel: View {
    let folder: String
    @State private var span = FolderChanges.Span.uncommitted
    @State private var changes: FolderChanges?
    @State private var loaded = false
    @State private var selected: String?
    @State private var diff: FileDiff?
    @FocusState private var focused: Bool

    private struct Asked: Equatable { let folder: String, span: FolderChanges.Span }
    private var file: ChangedFile? { changes?.files.first { $0.path == selected } }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Palette.hairline).frame(height: 1)
            GeometryReader { room in
                if let changes, !changes.files.isEmpty {
                    if room.size.width < 620 {
                        VStack(spacing: 0) {
                            list(changes).frame(height: min(190, room.size.height * 0.35))
                            Rectangle().fill(Palette.hairline).frame(height: 1)
                            content(changes)
                        }
                    } else {
                        HStack(spacing: 0) {
                            list(changes).frame(width: min(320, max(220, room.size.width * 0.27)))
                            Rectangle().fill(Palette.hairline).frame(width: 1)
                            content(changes)
                        }
                    }
                } else if loaded {
                    said(empty).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .task(id: Asked(folder: folder, span: span)) { await follow() }
        .onChange(of: selected) { Task { await loadDiff() } }
    }

    private var empty: String {
        guard FolderChanges.knows(folder) else { return AppLocalization.text("Open this from a folder on the canvas, or from a terminal.") }
        guard let changes else { return AppLocalization.text("This folder is in no Git repository, or is gone.") }
        if changes.commit == nil, span == .lastCommit { return AppLocalization.text("No commits yet.") }
        return AppLocalization.text(span == .uncommitted ? "Nothing has changed since the last commit." : "The last commit changed no files.")
    }

    // MARK: following it

    /// While the page is on screen and x in front: an agent at work goes on
    /// changing them.
    private func follow() async {
        changes = nil
        diff = nil
        loaded = false
        while !Task.isCancelled {
            if !loaded || NSApp.isActive {
                let now = FolderChanges.knows(folder) ? await FolderChanges.read(folder, span) : nil
                if Task.isCancelled { return }
                if now != changes { changes = now }
                loaded = true
                if file == nil { selected = now?.files.first?.path }
                await loadDiff()
            }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
        }
    }

    private func loadDiff() async {
        guard let changes, let file else { diff = nil; return }
        let asked = span, now = await FolderChanges.diff(of: file, asked, in: changes.top)
        guard selected == file.path, span == asked, now != diff else { return }
        diff = now
    }

    private func step(_ by: Int) {
        guard let files = changes?.files, let at = files.firstIndex(where: { $0.path == selected }), files.indices.contains(at + by) else { return }
        selected = files[at + by].path
    }

    // MARK: drawn

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text((folder as NSString).lastPathComponent)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Group {
                    if span == .lastCommit, let commit = changes?.commit {
                        Text(verbatim: "\(commit.hash) · \(commit.subject) · \(commit.date.formatted(.relative(presentation: .named)))")
                    } else if let changes, !changes.branch.isEmpty {
                        Text("\(Image(systemName: "arrow.triangle.branch")) \(changes.branch)")
                    } else {
                        Text((folder as NSString).abbreviatingWithTildeInPath)
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .truncationMode(.middle)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if let changes, !changes.files.isEmpty { Totals(files: changes.files) }
            Picker("", selection: $span) {
                Text(AppLocalization.text("Uncommitted")).tag(FolderChanges.Span.uncommitted)
                Text(AppLocalization.text("Last Commit")).tag(FolderChanges.Span.lastCommit)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, 22)
        .padding(.top, 30)
        .padding(.bottom, 16)
    }

    private func list(_ changes: FolderChanges) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(changes.files) { file in
                        FileRow(file: file, live: file.path == selected) { selected = file.path; focused = true }
                            .contextMenu {
                                Button(AppLocalization.text("Show in Finder")) { reveal(file, in: changes.top) }.disabled(file.kind == .deleted)
                                Button(AppLocalization.text("Copy Path")) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(file.path, forType: .string)
                                }
                            }
                    }
                    if changes.more > 0 { said(AppLocalization.format("And %@ more files.", changes.more)).padding(.vertical, 8) }
                }
                .padding(8)
            }
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onKeyPress(.upArrow) { step(-1); return .handled }
            .onKeyPress(.downArrow) { step(1); return .handled }
            .onChange(of: selected) { if let selected { reader.scrollTo(selected) } }
            .onAppear { focused = true }
        }
    }

    @ViewBuilder
    private func content(_ changes: FolderChanges) -> some View {
        VStack(spacing: 0) {
            if let file {
                HStack(spacing: 8) {
                    Text(file.old.map { "\($0) → \(file.path)" } ?? file.path)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer(minLength: 8)
                    if file.kind != .deleted { Quick("Show in Finder") { reveal(file, in: changes.top) } }
                }
                .padding(.horizontal, 16)
                .frame(height: 40)
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
            if let diff {
                if diff.binary || diff.lines.isEmpty {
                    said(AppLocalization.text(diff.binary ? "Not a text file: nothing to read here." : "Nothing to show for this file."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            // The first piece needs no line to part it from
                            // nothing, unless it says where it is.
                            ForEach(Array(diff.lines.enumerated()).drop { $0.element.kind == .hunk && $0.element.text.isEmpty }, id: \.offset) { _, line in
                                DiffRow(line: line)
                            }
                            if diff.cut { said(AppLocalization.format("Only the first %@ lines are shown.", diff.lines.count)).padding(16) }
                        }
                        .padding(.vertical, 6)
                    }
                    // Another file starts at its top.
                    .id(selected)
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func said(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
    }

    private func reveal(_ file: ChangedFile, in top: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: top).appendingPathComponent(file.path)])
    }

    // MARK: the pieces

    private struct Totals: View {
        let files: [ChangedFile]
        var body: some View {
            let added = files.compactMap(\.added).reduce(0, +), removed = files.compactMap(\.removed).reduce(0, +)
            HStack(spacing: 7) {
                Text(files.count == 1 ? AppLocalization.text("1 file") : AppLocalization.format("%@ files", files.count)).foregroundStyle(Palette.muted)
                Counts(added: added, removed: removed)
            }
            .font(.system(size: 12))
            .fixedSize()
        }
    }

    private struct Counts: View {
        let added: Int?
        let removed: Int?
        var body: some View {
            HStack(spacing: 5) {
                if let added, added > 0 { Text(verbatim: "+\(added)").foregroundStyle(Color.addedInk) }
                if let removed, removed > 0 { Text(verbatim: "−\(removed)").foregroundStyle(Color.removedInk) }
            }
            .monospacedDigit()
        }
    }

    private struct FileRow: View {
        let file: ChangedFile
        let live: Bool
        let pick: () -> Void
        @State private var hovering = false

        private var sign: (letter: String, colour: Color, word: String) {
            switch file.kind {
            case .modified: return ("M", Palette.muted, AppLocalization.text("Modified"))
            case .added: return ("A", .addedInk, AppLocalization.text(file.untracked ? "New, not in Git yet" : "Added"))
            case .deleted: return ("D", .removedInk, AppLocalization.text("Deleted"))
            case .renamed: return ("R", Palette.muted, AppLocalization.text("Renamed"))
            }
        }

        var body: some View {
            Button(action: pick) {
                HStack(spacing: 9) {
                    Text(verbatim: sign.letter)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(sign.colour)
                        .frame(width: 12)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.name)
                            .font(.system(size: 12.5, weight: live ? .medium : .regular))
                            .foregroundStyle(Palette.ink)
                            .strikethrough(file.kind == .deleted)
                        if !file.folder.isEmpty {
                            Text(file.folder).font(.system(size: 11)).foregroundStyle(Palette.muted).truncationMode(.head)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 4)
                    Counts(added: file.added, removed: file.removed).font(.system(size: 11)).fixedSize()
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(live ? Palette.wash : hovering ? Palette.hover : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(sign.word + ": " + file.path)
            .accessibilityLabel(sign.word + ": " + file.path)
            .accessibilityAddTraits(live ? .isSelected : [])
        }
    }

    private struct DiffRow: View {
        let line: DiffLine

        private var ground: Color {
            switch line.kind {
            case .added: return .green.opacity(0.13)
            case .removed: return .red.opacity(0.12)
            case .hunk: return Palette.wash.opacity(0.6)
            case .context, .note: return .clear
            }
        }

        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                number(line.old)
                number(line.new)
                // Told apart without the colour too.
                Text(verbatim: line.kind == .added ? "+" : line.kind == .removed ? "−" : " ")
                    .foregroundStyle(line.kind == .added ? Color.addedInk : Color.removedInk)
                    .frame(width: 20)
                Text(verbatim: !line.text.isEmpty ? line.text : line.kind == .hunk ? "⋯" : " ")
                    .foregroundStyle(line.kind == .hunk || line.kind == .note ? Palette.muted : Palette.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 12, design: .monospaced))
            .padding(.vertical, line.kind == .hunk ? 4 : 1)
            .padding(.trailing, 12)
            .background(ground)
        }

        private func number(_ value: Int?) -> some View {
            Text(verbatim: value.map(String.init) ?? "")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Palette.muted.opacity(0.7))
                .frame(width: 44, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}

private extension Color {
    /// Dark enough to read as words on white.
    static let addedInk = Palette.safe
    static let removedInk = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(srgbRed: 1, green: 0.45, blue: 0.42, alpha: 1)
                                                                    : NSColor(srgbRed: 0.72, green: 0.11, blue: 0.11, alpha: 1)
    })
}

extension Browser {
    func showChanges(in folder: String) { show(InternalPage(.changes, folder)) }
}
