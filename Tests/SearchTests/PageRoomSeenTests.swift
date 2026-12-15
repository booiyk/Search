import AppKit
import WebKit
import XCTest
@testable import Search

/// #1910: an agent's page in the room off every screen (PageRoom) counts
/// as seen, so its animation frames run and a UI that fades in shows; out
/// of the room it is as any page again. The room is the app's own window,
/// borderless and far off every screen, never key.
@MainActor
final class PageRoomSeenTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func visibility(_ web: WKWebView) async throws -> String {
        try await web.evaluateJavaScript("document.visibilityState") as? String ?? "?"
    }

    /// Until the page reports `want`: visibility follows the room's
    /// occlusion, which arrives when WebKit gets to it — in a busy full
    /// run, later than any fixed pause.
    private func untilVisible(_ web: WKWebView, _ want: String) async throws -> String {
        for _ in 0..<100 {
            let seen = try await visibility(web)
            if seen == want { return seen }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        return try await visibility(web)
    }

    func testAPageInTheRoomIsSeenAndOutOfItIsNot() async throws {
        _ = NSApplication.shared
        let room = PageRoom.shared.made()
        let page = PageView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: WKWebViewConfiguration())
        room.contentView?.addSubview(page)
        defer { page.removeFromSuperview() }
        let inRoom = try await untilVisible(page, "visible")
        XCTAssertEqual(inRoom, "visible")
        page.removeFromSuperview()
        let out = try await untilVisible(page, "hidden")
        XCTAssertEqual(out, "hidden")
    }
}
