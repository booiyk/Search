import AppKit
import SwiftTerm
import WebKit

/// Keep terminal web links in the window that owns the session.
@MainActor
final class SearchTerminalView: LocalProcessTerminalView {
    var openWeb: ((URL) -> Void)?
    private var localPress: (point: CGPoint, url: URL)?

    override func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        if let url = Self.webURL(request.link, explicit: request.isExplicit), let openWeb {
            openWeb(url)
        } else {
            super.requestOpenLink(source: source, request: request)
        }
    }

    static func webURL(_ text: String, explicit: Bool = false) -> URL? {
        guard !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              !text.contains(where: \.isWhitespace) else { return nil }
        let candidate = explicit ? text : SelectedAddress.trimmed(text)
        if explicit, !candidate.lowercased().hasPrefix("http://"), !candidate.lowercased().hasPrefix("https://") { return nil }
        guard let url = Address.url(from: candidate),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host()?.isEmpty == false else { return nil }
        if let port = url.port, !(1...65535).contains(port) { return nil }
        return Address.reachable(url) ?? url
    }

    // SwiftTerm detects scheme URLs and file paths; bare dev-server addresses
    // need a small fallback. Keep normal selection and mouse reporting intact.
    override func mouseDown(with event: NSEvent) {
        localPress = nil
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           event.clickCount == 1, let url = localURL(at: convert(event.locationInWindow, from: nil)) {
            localPress = (convert(event.locationInWindow, from: nil), url)
            window?.makeFirstResponder(self)
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if let press = localPress {
            localPress = nil
            let point = convert(event.locationInWindow, from: nil)
            if event.modifierFlags.contains(.command), hypot(point.x - press.point.x, point.y - press.point.y) < 3,
               localURL(at: point) == press.url { openWeb?(press.url) }
            return
        }
        super.mouseUp(with: event)
    }

    private func localURL(at point: CGPoint) -> URL? {
        guard bounds.contains(point), let snapshot = terminalContentSnapshot(region: .viewport) else { return nil }
        let dims = snapshot.inputState.dimensions
        guard dims.cols > 0, dims.rows > 0 else { return nil }
        let optimal = getOptimalFrameSize().size
        let scrollbar = scrollerStyle == .legacy && subviews.contains(where: { $0 is NSScroller && !$0.isHidden })
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let cellWidth = (optimal.width - scrollbar) / CGFloat(dims.cols)
        let cellHeight = optimal.height / CGFloat(dims.rows)
        guard cellWidth > 0, cellHeight > 0 else { return nil }
        let row = Int((bounds.maxY - point.y) / cellHeight), col = Int(point.x / cellWidth)
        guard snapshot.rows.indices.contains(row), col >= 0, col < dims.cols else { return nil }
        var first = row, last = row
        while first > 0, snapshot.rows[first].isWrapped { first -= 1 }
        while last + 1 < snapshot.rows.count, snapshot.rows[last + 1].isWrapped { last += 1 }
        var text = "", offset = 0
        for line in first...last {
            for (index, cell) in snapshot.rows[line].cells.enumerated() where cell.width > 0 {
                if line == row, index <= col { offset = text.utf16.count }
                text += cell.isBlank ? " " : cell.text
            }
        }
        return Self.localURL(in: text, utf16Offset: offset)
    }

    static func localURL(in text: String, utf16Offset: Int) -> URL? {
        let pattern = #"(?<![\w@/])(?:localhost|[\w-]+\.localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\]):[0-9]{1,5}(?![0-9])(?:[/?#][^\s<>\"']*)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) where NSLocationInRange(utf16Offset, match.range) {
            return webURL((text as NSString).substring(with: match.range))
        }
        return nil
    }
}

extension Browser {
    var terminalForWeb: Tab? {
        guard let source = tabInFront, source.isWeb, source.page == nil else { return nil }
        return tabs.filter { $0.shy == source.shy && $0.terminal?.isRunning == true }
            .max { $0.touched < $1.touched }
    }

    /// Selection when there is one, otherwise the page address; one explicit paste.
    func sendPageToTerminal() {
        guard let source = tabInFront, let target = terminalForWeb, let session = target.terminal,
              let url = source.address else { return }
        let send: (String) -> Void = { [weak self, weak source, weak target, weak session] selection in
            guard let self, let source, let target, let session,
                  self.tabInFront === source, source.address == url, target.terminal === session,
                  self.tabs.contains(where: { $0 === target }) else { return }
            let text = selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? url.absoluteString : selection
            guard session.pasteWebText(text) else { return }
            self.focusPane(target)
            self.announce(AppLocalization.text("Sent to ") + target.label)
        }
        guard let web = source.built else { return send("") }
        web.evaluateJavaScript(PageView.selected, in: nil, in: .defaultClient) { result in
            send((try? result.get()) as? String ?? "")
        }
    }
}
