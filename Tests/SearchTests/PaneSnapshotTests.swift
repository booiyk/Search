import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class PaneSnapshotTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    func testNativePageGetsASnapshotWhenSplitViewOpens() async throws {
        _ = NSApplication.shared
        let first = Tab(bench: true), second = Tab(bench: true)
        let stage = PaneStage(frame: CGRect(x: 0, y: 0, width: 800, height: 500))
        stage.show([first], split: nil, focused: first.id)
        let window = NSWindow(contentRect: stage.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = NSView(frame: stage.bounds)
        window.contentView = root
        root.addSubview(stage)
        defer { window.contentView = nil; window.close() }
        stage.layoutSubtreeIfNeeded()
        let native = NSHostingView(rootView: PanePageView(tab: first.id) { Color(.sRGB, red: 1, green: 0, blue: 0) })
        native.frame = stage.bounds
        root.addSubview(native)
        native.layoutSubtreeIfNeeded()

        stage.show([first, second], split: TabSplit(left: first.id, right: second.id), focused: first.id)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(stage.motionNow.count, 1, "the native overlay must move through its own picture")
        let image = try XCTUnwrap(stage.subviews.compactMap { $0 as? MovingPicture }.first?.image)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
        let color = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(color.redComponent, 0.8, "capture the native content, not a stand-in")
        XCTAssertLessThan(color.greenComponent, 0.2)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(stage.motionNow.isEmpty, "pictures are removed after the transition")
    }

    func testWebSnapshotsStayBelowTheStagesChrome() async throws {
        _ = NSApplication.shared
        let web = Tab(bench: true), next = Tab(bench: true)
        web.restore(url: URL(string: "about:blank#snapshot")!, title: "Web")
        XCTAssertTrue(web.wake())
        defer { web.close(); next.close() }
        let stage = PaneStage(frame: CGRect(x: 0, y: 0, width: 800, height: 500))
        stage.show([web], split: nil, focused: web.id)
        let window = NSWindow(contentRect: stage.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = NSView(frame: stage.bounds)
        window.contentView = root
        root.addSubview(stage)
        let layer = PanePictures(frame: root.bounds)
        root.addSubview(layer)
        stage.pictureLayer = layer
        defer { window.contentView = nil; window.close() }
        stage.layoutSubtreeIfNeeded()

        stage.show([web, next], split: TabSplit(left: web.id, right: next.id), focused: web.id)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(stage.motionNow.count, 1)
        XCTAssertEqual(stage.subviews.compactMap { $0 as? MovingPicture }.count, 1,
                       "a web-only transition keeps its existing layer below Find and sign-in cards")
        XCTAssertTrue(layer.subviews.isEmpty)
        try await Task.sleep(for: .milliseconds(600))
    }

    func testTerminalAndCanvasPicturesTravelAboveTheirLiveOverlays() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        // The animation sequence outlasts the delayed session save. Keep this
        // split out of the next test's window.
        browser.leaveFiles()
        let prefs = browser.prefs
        let saved = (prefs.splitView, prefs.usesTabGroups, prefs.splitControls, Motion.instant, Motion.testReduceMotion)
        prefs.splitView = true
        prefs.usesTabGroups = false
        prefs.splitControls = false
        Motion.instant = false
        Motion.testReduceMotion = false
        let canvas = browser.newTab()
        XCTAssertTrue(canvas.openCanvas(id: UUID().uuidString.lowercased()))
        let terminal = browser.newTab()
        let session = "pane-snapshot-" + UUID().uuidString.lowercased()
        XCTAssertTrue(terminal.openTerminal(session: session, directory: NSTemporaryDirectory()))
        browser.pair(terminal, with: canvas, onLeft: false)
        browser.focusPane(terminal)
        browser.editing = false
        let host = NSHostingView(rootView: SplitStage(browser: browser, aheadDrawn: browser.aheadDrawn))
        host.frame = CGRect(x: 0, y: 0, width: 1000, height: 500)
        let window = NSWindow(contentRect: host.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        browser.window = window
        defer {
            window.contentView = nil
            window.close()
            browser.window = nil
            browser.closeAll()
            TerminalSession.killSession(session)
            prefs.splitView = saved.0
            prefs.usesTabGroups = saved.1
            prefs.splitControls = saved.2
            Motion.instant = saved.3
            Motion.testReduceMotion = saved.4
        }
        try await Task.sleep(for: .milliseconds(350))
        host.layoutSubtreeIfNeeded()
        let stage = try XCTUnwrap(descendant(PaneStage.self, in: host))
        let layer = try XCTUnwrap(stage.pictureLayer)
        XCTAssertEqual(layer.bounds.size, stage.bounds.size)

        browser.swapSplit()
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(stage.motionNow.count, 2)
        let pictures = layer.subviews.compactMap { $0 as? MovingPicture }
        XCTAssertEqual(pictures.count, 2, "both native pages are drawn in the layer over PaneLayers")
        for picture in pictures {
            XCTAssertGreaterThan(try XCTUnwrap(picture.image).size.width, 400)
            let center = picture.convert(CGPoint(x: picture.bounds.midX, y: picture.bounds.midY), to: nil)
            let hit = try XCTUnwrap(host.hitTest(host.convert(center, from: nil)))
            XCTAssertFalse(hit === picture || hit.isDescendant(of: layer), "the picture must pass clicks to live content")
            var over: NSView = picture
            while let parent = over.superview, !terminal.terminal!.view.isDescendant(of: parent) { over = parent }
            let parent = try XCTUnwrap(over.superview)
            let nativeBranch = try XCTUnwrap(parent.subviews.first { terminal.terminal!.view.isDescendant(of: $0) })
            XCTAssertGreaterThan(try XCTUnwrap(parent.subviews.firstIndex(of: over)),
                                 try XCTUnwrap(parent.subviews.firstIndex(of: nativeBranch)),
                                 "the snapshot must paint above the native pages")
        }
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(layer.subviews.isEmpty)
        XCTAssertTrue(stage.motionNow.isEmpty)

        browser.detachSplit(canvas)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(stage.motionNow.count, 2, "both native pages are captured while leaving the split")
        try await Task.sleep(for: .milliseconds(600))
        browser.select(canvas)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))

        browser.pair(terminal, with: canvas, onLeft: false)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(stage.motionNow.count, 1, "the canvas has a snapshot while making room for Terminal")
        try await Task.sleep(for: .milliseconds(600))
        Motion.testReduceMotion = true
        browser.swapSplit()
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(stage.motionNow.count, 2, "Reduce Motion keeps the native dissolve")
        for picture in layer.subviews.compactMap({ $0 as? MovingPicture }) {
            XCTAssertNil(picture.layer?.animation(forKey: "position"), "Reduce Motion does not move the picture")
        }
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertTrue(layer.subviews.isEmpty)
    }

    private func descendant<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
        if let found = view as? V { return found }
        return view.subviews.compactMap { descendant(type, in: $0) }.first
    }
}
