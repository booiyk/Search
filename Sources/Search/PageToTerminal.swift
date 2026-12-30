import AppKit
import WebKit

/// What went wrong on a page you are building, kept so it can be sent to an
/// agent: what the page threw, what it wrote with console.error, and files
/// that didn't load. Only on sites in Developer Mode (DevMode.swift), in the
/// page itself, the last 30, and gone with the page.
@MainActor
enum PageErrors {
    static let most = 30

    /// In the page's own world: its console is only reachable there.
    static let script = """
    (() => {
        if (window.__searchErrors) return;
        const kept = [];
        const text = (value) => {
            try {
                if (value instanceof Error) return value.stack ? value.name + ": " + value.message + "\\n" + value.stack : String(value);
                if (typeof value === "object" && value !== null) return JSON.stringify(value);
                return String(value);
            } catch (error) { return "?"; }
        };
        const keep = (line) => {
            kept.push(line.slice(0, 1000));
            if (kept.length > \(most)) kept.shift();
        };
        addEventListener("error", (event) => {
            const from = event.target;
            if (from && from !== window) keep("Failed to load " + (from.currentSrc || from.src || from.href || from.localName));
            else keep(event.message + " (" + (event.filename || location.href) + ":" + event.lineno + ":" + event.colno + ")");
        }, true);
        addEventListener("unhandledrejection", (event) => keep("Unhandled rejection: " + text(event.reason)));
        const said = console.error;
        console.error = function (...words) {
            keep("console.error: " + words.map(text).join(" "));
            return said.apply(this, words);
        };
        Object.defineProperty(window, "__searchErrors", { value: () => kept.slice() });
    })();
    """

    static let read = "typeof window.__searchErrors === 'function' ? window.__searchErrors() : null"

    /// As it is typed for the agent, the page's address first. Nil for none.
    nonisolated static func text(_ errors: [String], at url: URL) -> String? {
        guard !errors.isEmpty else { return nil }
        return "Errors on " + url.absoluteString + ":\n" + errors.map { "- " + $0 }.joined(separator: "\n") + "\n"
    }
}

/// Pictures of pages on their way to an agent, which reads them as files.
/// In the Mac's temporary folder, for this user only; each goes after a day.
enum PageShots {
    static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("x-page-pictures", isDirectory: true) }

    static func keep(_ png: Data, now: Date = Date()) throws -> URL {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for old in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let made = (try? old.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now
            if now.timeIntervalSince(made) > 24 * 3600 { try? files.removeItem(at: old) }
        }
        let file = folder.appendingPathComponent("page-\(Int(now.timeIntervalSince1970 * 1000)).png")
        try png.write(to: file, options: .atomic)
        return file
    }
}

extension Browser {
    /// Where the page in front goes, and the way to put words there as long
    /// as both are still what they were when you asked.
    private func pageForTerminal() -> (web: WKWebView?, url: URL, send: (String) -> Void)? {
        guard let source = tabInFront, let target = terminalForWeb, let session = target.terminal,
              let url = source.address else { return nil }
        return (source.built, url, { [weak self, weak source, weak target, weak session] text in
            guard let self, let source, let target, let session,
                  self.tabInFront === source, source.address == url, target.terminal === session,
                  self.tabs.contains(where: { $0 === target }), session.pasteWebText(text) else { return }
            self.focusPane(target)
            self.announce(AppLocalization.text("Sent to ") + target.label)
        })
    }

    /// Selection when there is one, otherwise the page address; one explicit paste.
    func sendPageToTerminal() {
        guard let page = pageForTerminal() else { return }
        guard let web = page.web else { return page.send(page.url.absoluteString) }
        web.evaluateJavaScript(PageView.selected, in: nil, in: .defaultClient) { result in
            let selection = (try? result.get()) as? String ?? ""
            let blank = selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            page.send(blank ? page.url.absoluteString : selection)
        }
    }

    /// Not from a private tab, which leaves no file behind.
    var canSendPicture: Bool { terminalForWeb != nil && tabInFront?.shy == false && tabInFront?.built != nil }

    /// What the page shows now, as a picture's path and the page's address.
    func sendPictureToTerminal() {
        guard canSendPicture, let page = pageForTerminal(), let web = page.web else { return }
        let failed = { [weak self] in _ = self?.announce(AppLocalization.text("Couldn't capture this page")) }
        web.takeSnapshot(with: WKSnapshotConfiguration()) { image, _ in
            MainActor.assumeIsolated {
                guard let image, let png = SnapGeometry.png(image)?.png, let file = try? PageShots.keep(png),
                      let path = SearchTerminalView.typedPath(file.path) else { return failed() }
                page.send(path + " " + page.url.absoluteString + " ")
            }
        }
    }

    var canSendErrors: Bool {
        guard terminalForWeb != nil, let tab = tabInFront, tab.built != nil else { return false }
        return DevMode.shared.isOn(tab)
    }

    func sendErrorsToTerminal() {
        guard canSendErrors, let page = pageForTerminal(), let web = page.web else { return }
        web.evaluateJavaScript(PageErrors.read, in: nil, in: .page) { [weak self] result in
            guard let errors = (try? result.get()) as? [String] else {
                // Up since before Developer Mode was turned on for it.
                self?.announce(AppLocalization.text("Reload the page first, so its errors can be read"))
                return
            }
            guard let text = PageErrors.text(errors, at: page.url) else {
                self?.announce(AppLocalization.text("No errors on this page"))
                return
            }
            page.send(text)
        }
    }
}
