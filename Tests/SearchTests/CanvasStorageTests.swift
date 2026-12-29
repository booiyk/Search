import XCTest
@testable import Search

@MainActor
final class CanvasStorageTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    func testCanvasSavesAndReloadsInsideTheStoreWorld() throws {
        let id = UUID().uuidString.lowercased()
        let canvas = CanvasSession(id: id)
        canvas.setAgent(.claude)
        let file = Store.file("canvas").appendingPathComponent("canvas-\(id).json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(CanvasSession(id: id).agent, .claude)
    }

    func testCanvasZoomAndAgentOffsetSaveReloadAndClamp() throws {
        let id = UUID().uuidString.lowercased()
        let canvas = CanvasSession(id: id)
        canvas.setZoom(2)
        canvas.moveAgent(to: CGPoint(x: 60, y: -30))
        canvas.commitMove()
        let reloaded = CanvasSession(id: id)
        XCTAssertEqual(reloaded.zoom, 2, accuracy: 0.001)
        XCTAssertEqual(reloaded.agentOffset.x, 60, accuracy: 0.001)
        XCTAssertEqual(reloaded.agentOffset.y, -30, accuracy: 0.001)
        reloaded.setZoom(99)
        XCTAssertEqual(reloaded.zoom, CanvasSession.zoomLimits.upperBound, accuracy: 0.001)
        reloaded.setZoom(0.01)
        XCTAssertEqual(reloaded.zoom, CanvasSession.zoomLimits.lowerBound, accuracy: 0.001)
        // Unpersisted (mid-pinch) zoom writes nothing.
        let other = UUID().uuidString.lowercased()
        let ephemeral = CanvasSession(id: other)
        ephemeral.setZoom(2, persist: false)
        XCTAssertEqual(CanvasSession(id: other).zoom, 1, accuracy: 0.001)
    }

    func testUndoAndRedoWalkTheBoardsChanges() throws {
        let id = UUID().uuidString.lowercased()
        let canvas = CanvasSession(id: id)
        XCTAssertFalse(canvas.undo(), "nothing to undo leaves ⌘Z to the rest of the app")
        let one = FileManager.default.temporaryDirectory.appendingPathComponent("one-\(id)")
        canvas.add([one])
        let node = try XCTUnwrap(canvas.folders.first)
        // A drag is many moves and one step.
        for x in stride(from: 10.0, through: 90, by: 10) { canvas.move(node.id, to: CGPoint(x: x, y: 5)) }
        canvas.commitMove()
        canvas.toggleConnection(node.id)
        canvas.remove(node.id)
        XCTAssertTrue(canvas.folders.isEmpty)
        XCTAssertTrue(canvas.undo())
        XCTAssertEqual(canvas.folders.first?.connected, false)
        XCTAssertTrue(canvas.undo())
        XCTAssertEqual(canvas.folders.first?.connected, true)
        XCTAssertEqual(canvas.folders.first?.x, 90)
        XCTAssertTrue(canvas.undo())
        XCTAssertEqual(canvas.folders.first?.x, node.x)
        XCTAssertEqual(CanvasSession(id: id).folders.first?.x, node.x, "an undo is saved too")
        XCTAssertTrue(canvas.redo())
        XCTAssertEqual(canvas.folders.first?.x, 90)
        canvas.setAgent(.claude)
        XCTAssertFalse(canvas.canRedo, "a new change ends what could be redone")
    }

    func testSlotsReadOldFilesAndNumberFurtherTerminals() {
        let slots = CanvasAgent.slots(in: ["claude": "t-1", "codex#2": "t-3", "codex": "t-2", "claude#x": "t-4", "gone": "t-5", "codex#1": "t-6"])
        XCTAssertEqual(slots.map(\.label), ["Codex", "Codex 2", "Claude"])
        XCTAssertEqual(slots.map(\.name), ["t-2", "t-3", "t-1"])
    }

    func testYourOwnAgentIsOfferedOnceItHasACommand() {
        let was = Store.settings.string(forKey: CanvasAgent.customKey)
        defer { Store.settings.set(was, forKey: CanvasAgent.customKey) }
        Store.settings.set("  ", forKey: CanvasAgent.customKey)
        XCTAssertFalse(CanvasAgent.offered.contains(.custom))
        Store.settings.set("/opt/bin/aider --model x", forKey: CanvasAgent.customKey)
        XCTAssertTrue(CanvasAgent.offered.contains(.custom))
        XCTAssertEqual(CanvasAgent.custom.title, "aider")
        XCTAssertEqual(CanvasAgent.custom.command, "/opt/bin/aider --model x")
    }

    func testLegacyCanvasFileWithoutZoomOrOffset() throws {
        let id = UUID().uuidString.lowercased()
        let folder = Store.file("canvas")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"folders":[],"agent":"claude"}"#.utf8)
            .write(to: folder.appendingPathComponent("canvas-\(id).json"))
        let canvas = CanvasSession(id: id)
        XCTAssertEqual(canvas.agent, .claude)
        XCTAssertEqual(canvas.zoom, 1, accuracy: 0.001)
        XCTAssertEqual(canvas.agentOffset, .zero)
    }

    func testProbeDoesNotReadOrWriteTheLegacyCanvasFolder() throws {
        let id = UUID().uuidString.lowercased()
        let old = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("x/canvas", isDirectory: true)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let file = old.appendingPathComponent("canvas-\(id).json")
        let original = Data(#"{"folders":[],"agent":"opencode"}"#.utf8)
        try original.write(to: file)
        let canvas = CanvasSession(id: id)
        XCTAssertEqual(canvas.agent, .codex, "a probe must not import the shared legacy data")
        canvas.setAgent(.claude)
        XCTAssertEqual(try Data(contentsOf: file), original, "a probe must leave legacy data intact")
    }

    func testMigrationCopiesLegacyCanvasesAndPreservesAnExistingDestination() throws {
        let root = TestWorld.home.appendingPathComponent(UUID().uuidString)
        let old = root.appendingPathComponent("x/canvas", isDirectory: true)
        let destination = root.appendingPathComponent("Search/canvas", isDirectory: true)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let name = "canvas-utama.json"
        let original = Data(#"{"folders":[],"agent":"claude"}"#.utf8)
        try original.write(to: old.appendingPathComponent(name))

        CanvasSession.migrate(from: old, to: destination)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent(name)), original)
        XCTAssertEqual(try Data(contentsOf: old.appendingPathComponent(name)), original)
        let changed = Data(#"{"folders":[],"agent":"opencode"}"#.utf8)
        try changed.write(to: destination.appendingPathComponent(name))
        CanvasSession.migrate(from: old, to: destination)
        XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent(name)), changed)
    }
}
