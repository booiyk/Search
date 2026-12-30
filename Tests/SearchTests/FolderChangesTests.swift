import XCTest
@testable import Search

/// What the page of a folder's changes reads out of Git.
@MainActor
final class FolderChangesTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    private var folder: URL!

    override func setUp() async throws {
        guard FolderGit.tool != nil else { throw XCTSkip("git required") }
        folder = TestWorld.home.appendingPathComponent("repo 'x' \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try git("init", "-q", "-b", "trunk")
    }

    @discardableResult
    private func git(_ words: String...) throws -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: try XCTUnwrap(FolderGit.tool))
        process.arguments = ["-C", folder.path, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false"] + words
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private func write(_ name: String, _ text: String) throws {
        let file = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    func testEveryKindOfChangeIsListedAndRead() async throws {
        let odd = "src/a \"b\"\té\n:(x).txt"
        try write(odd, "one\ntwo\nthree\n")
        try write("gone.txt", "bye\n")
        try write("old name.txt", (1...20).map { "line \($0)\n" }.joined())
        try Data([0, 1, 2, 0, 255]).write(to: folder.appendingPathComponent("picture.bin"))
        try git("add", "-A"); try git("commit", "-q", "-m", "Start: tabs\tand all")
        try write(odd, "one\n2\nthree\nfour\n")
        try FileManager.default.removeItem(at: folder.appendingPathComponent("gone.txt"))
        try git("mv", "old name.txt", "new name.txt")
        try Data([0, 9, 2, 0, 255]).write(to: folder.appendingPathComponent("picture.bin"))
        try write("fresh/-new.txt", "hello\n\tthere")
        try write(".gitignore", "ignored.txt\n")
        try write("ignored.txt", "no\n")

        // From a folder inside it as from its top.
        let read = await FolderChanges.read(folder.appendingPathComponent("src").path, .uncommitted)
        let changes = try XCTUnwrap(read)
        XCTAssertEqual(changes.branch, "trunk")
        XCTAssertEqual(changes.commit?.subject, "Start: tabs\tand all")
        let files = Dictionary(uniqueKeysWithValues: changes.files.map { ($0.path, $0) })
        XCTAssertEqual(Set(files.keys), [odd, "gone.txt", "new name.txt", "picture.bin", "fresh/-new.txt", ".gitignore"])
        XCTAssertEqual(files[odd]?.kind, .modified)
        XCTAssertEqual(files[odd]?.added, 2)
        XCTAssertEqual(files[odd]?.removed, 1)
        XCTAssertEqual(files["gone.txt"]?.kind, .deleted)
        XCTAssertEqual(files["new name.txt"]?.kind, .renamed)
        XCTAssertEqual(files["new name.txt"]?.old, "old name.txt")
        XCTAssertNil(files["picture.bin"]?.added)
        XCTAssertEqual(files["fresh/-new.txt"]?.untracked, true)

        func diff(_ name: String) async throws -> FileDiff { await FolderChanges.diff(of: try XCTUnwrap(files[name]), .uncommitted, in: changes.top) }
        let changed = try await diff(odd)
        XCTAssertEqual(changed.lines.map(\.kind), [.hunk, .context, .removed, .added, .context, .added])
        XCTAssertEqual(changed.lines[2], DiffLine(kind: .removed, old: 2, text: "two"))
        XCTAssertEqual(changed.lines[3], DiffLine(kind: .added, new: 2, text: "2"))
        XCTAssertEqual(changed.lines[5], DiffLine(kind: .added, new: 4, text: "four"))
        let fresh = try await diff("fresh/-new.txt")
        XCTAssertEqual(fresh.lines.map(\.kind), [.hunk, .added, .added, .note])
        XCTAssertEqual(fresh.lines[2].text, "    there")
        let binary = try await diff("picture.bin")
        XCTAssertTrue(binary.binary)
        let gone = try await diff("gone.txt")
        XCTAssertEqual(gone.lines.map(\.kind), [.hunk, .removed])

        // Once committed there is nothing left, and the commit has it all.
        try git("add", "-A"); try git("commit", "-q", "-m", "Second")
        let after = await FolderChanges.read(folder.path, .uncommitted)
        XCTAssertEqual(after?.files, [])
        let last = await FolderChanges.read(folder.path, .lastCommit)
        XCTAssertEqual(last?.commit?.subject, "Second")
        XCTAssertEqual(last?.files.count, 6)
        let there = try XCTUnwrap(last?.files.first { $0.path == odd })
        let committed = await FolderChanges.diff(of: there, .lastCommit, in: changes.top)
        XCTAssertEqual(committed, changed)
    }

    func testBeforeTheFirstCommitAndOutsideARepository() async throws {
        try write("first.txt", "a\n")
        try git("add", "first.txt")
        let none = await FolderChanges.read(folder.path, .lastCommit)
        XCTAssertEqual(none?.files, [])
        XCTAssertNil(none?.commit)
        let staged = await FolderChanges.read(folder.path, .uncommitted)
        XCTAssertEqual(staged?.files, [ChangedFile(path: "first.txt", kind: .added, added: 1, removed: 0)])
        try git("commit", "-q", "-m", "One")
        let first = await FolderChanges.read(folder.path, .lastCommit)
        XCTAssertEqual(first?.files.map(\.path), ["first.txt"], "the first commit, against nothing")
        let outside = await FolderChanges.read("/usr/bin", .uncommitted)
        XCTAssertNil(outside)
        let missing = await FolderChanges.read(folder.path + "/nowhere", .uncommitted)
        XCTAssertNil(missing)
    }

    /// A repository can name programs for showing its changes: none is run,
    /// and nothing in it is written.
    func testNoProgramOfTheRepositorysIsRun() async throws {
        let mark = folder.deletingLastPathComponent().appendingPathComponent("ran-\(UUID().uuidString)")
        let trap = folder.deletingLastPathComponent().appendingPathComponent("trap-\(UUID().uuidString)")
        try "#!/bin/sh\ntouch '\(mark.path)'\ncat \"$1\" 2>/dev/null\n".write(to: trap, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: trap.path)
        let quoted = "'" + trap.path + "'"
        try write(".gitattributes", "*.txt diff=evil\n")
        try write("a.txt", "one\n")
        try git("add", "-A"); try git("commit", "-q", "-m", "One")
        for key in ["diff.external", "diff.evil.command", "diff.evil.textconv", "core.fsmonitor", "core.pager", "gpg.program"] { try git("config", key, quoted) }
        try git("config", "log.showSignature", "true")
        try write("a.txt", "two\n")
        let index = folder.appendingPathComponent(".git/index")
        let before = try Data(contentsOf: index)
        for span in FolderChanges.Span.allCases {
            let read = await FolderChanges.read(folder.path, span)
            let changes = try XCTUnwrap(read)
            for file in changes.files {
                let diff = await FolderChanges.diff(of: file, span, in: changes.top)
                XCTAssertFalse(diff.lines.isEmpty)
            }
        }
        _ = await FolderGit.read(folder.path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: mark.path))
        XCTAssertEqual(try Data(contentsOf: index), before)
    }

    func testAFolderNobodyWorksInIsNotRead() throws {
        XCTAssertFalse(FolderChanges.knows(folder.path))
        let key = UUID().uuidString.lowercased(), store = Store.file("canvas")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        let file = store.appendingPathComponent("canvas-\(key).json")
        try JSONEncoder().encode(["folders": [CanvasNode(name: "x", path: folder.path, x: 0, y: 0)]]).write(to: file)
        XCTAssertTrue(FolderChanges.knows(folder.path))
        XCTAssertFalse(FolderChanges.knows(folder.path + "/src"))
        try FileManager.default.removeItem(at: file)
        XCTAssertFalse(FolderChanges.knows(folder.path))
    }

    func testAVeryLongChangeIsCut() {
        let text = "@@ -0,0 +1,9000 @@\n" + (1...9000).map { "+line \($0)" }.joined(separator: "\n")
        let diff = FolderChanges.parse(diff: text)
        XCTAssertTrue(diff.cut)
        XCTAssertEqual(diff.lines.count, FolderChanges.mostLines)
    }

    func testTheAddressKeepsTheFolder() throws {
        for path in ["/Users/x/a b", "/tmp/50% #1?/é", "/a"] {
            let page = InternalPage(.changes, path)
            XCTAssertEqual(page.detail, path)
            XCTAssertEqual(InternalPage(url: page.url), page, page.url.absoluteString)
        }
        XCTAssertEqual(InternalPage(.changes, "/Users/x/toko").title, AppLocalization.format("Changes in %@", "toko"))
        XCTAssertEqual(InternalPage(.settings, "privacy").url.absoluteString, "search://settings/privacy")
    }
}
