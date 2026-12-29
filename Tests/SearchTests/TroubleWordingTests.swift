import XCTest
@testable import Search

/// The error page knows a failure by its message, which is written in the
/// Mac's language: matched against English alone, every failure on an
/// Indonesian Mac lost its own explanation.
@MainActor
final class TroubleWordingTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    func testEveryFailureTheBrowserWritesIsKnownWhateverTheLanguage() {
        let cases: [(String, Wording.Kind)] = [
            (AppLocalization.text("The site refused the connection."), .refused),
            (DNSRetryPolicy.offline, .offline), (DNSRetryPolicy.offlineWaiting, .waiting),
            (DNSRetryPolicy.lost, .lost), (DNSRetryPolicy.lostTrying, .reconnecting),
            (AppLocalization.text("The site took too long to answer."), .timeout),
            (AppLocalization.text("The connection isn't secure."), .insecure),
            (DNSRetryPolicy.gaveUp, .notFound), (DNSRetryPolicy.trying, .retrying),
            (AppLocalization.text("This page kept crashing."), .crashed),
            (AppLocalization.text("This Wi-Fi needs you to sign in first."), .captive),
        ]
        for (message, kind) in cases {
            let words = Wording(message)
            XCTAssertEqual(words.kind, kind, message)
            XCTAssertFalse(words.lead.isEmpty, message)
            XCTAssertFalse((words.lead + words.tail).contains("\\n"), message)
        }
        XCTAssertEqual(Wording("Something new.").kind, .other)
    }

    /// Both halves of each heading, and the messages they are found by, are
    /// in the Indonesian catalog.
    func testTheHeadingsHaveTwoLinesInTheCatalogToo() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/id.lproj/Localizable.strings")
        let catalog = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: String])
        for key in ["The site refused\nthe connection.", "No\nconnection.", "Couldn't find\nthis site.", "The page didn't\nload."] {
            XCTAssertEqual(catalog[key]?.split(separator: "\n").count, 2, key)
        }
    }
}
