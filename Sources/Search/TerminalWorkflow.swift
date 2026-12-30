import AppKit
import SwiftTerm
import WebKit

/// Keep terminal web links in the window that owns the session.
@MainActor
final class SearchTerminalView: LocalProcessTerminalView {
    var openWeb: ((URL) -> Void)?
    /// What you type, on its way to the shell.
    var typed: ((ArraySlice<UInt8>) -> Void)?
    private var localPress: (point: CGPoint, url: URL)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("made in code") }

    override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        super.send(source: source, data: data)
        typed?(data)
    }

    // MARK: files dropped: their paths, typed, as Terminal does

    private func files(in drag: NSDraggingInfo) -> [URL] {
        drag.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        files(in: sender).isEmpty ? [] : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let paths = files(in: sender).compactMap { Self.typedPath($0.path) }
        guard !paths.isEmpty else { return false }
        pasteText(paths.joined(separator: " ") + " ")
        window?.makeFirstResponder(self)
        return true
    }

    /// A path as a shell reads it back, every other character behind a
    /// backslash. Nil for a name with a line break or another control
    /// character, which a shell would take for a key.
    static func typedPath(_ path: String) -> String? {
        guard !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) else { return nil }
        return path.map { character in
            let plain = !character.isASCII || character.isLetter || character.isNumber || "/._-+,:@%".contains(character)
            return plain ? String(character) : "\\" + String(character)
        }.joined()
    }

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
}
