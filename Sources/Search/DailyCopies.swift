import AppKit

/// History, bookmarks, canvases and the terminals' folders, once a day into
/// that day's folder in Backups (Store.swift), beside the tabs and pins it
/// already keeps: Backups/<yyyy-MM-dd>/data. Fourteen days, on this Mac only.
///
/// What you clear is cleared here too. Clearing history empties Backups or
/// the days concerned, as it always did; taking single pages out of history
/// takes every copy of the history with it (`forgetHistory`), and the next
/// one is made without them.
enum DailyCopies {
    static func keeps(_ name: String) -> Bool {
        name.hasSuffix(".json") && !name.contains(".unreadable-")
            && (name.hasPrefix("history") || name.hasPrefix("bookmarks") || name == "terminals.json")
    }

    private static func data(of day: URL) -> URL { day.appendingPathComponent("data", isDirectory: true) }

    /// Today's, unless there is one. True if it was made now.
    @discardableResult
    static func make() -> Bool {
        Backups.lock.lock()
        defer { Backups.lock.unlock() }
        let files = FileManager.default
        let day = Backups.folder.appendingPathComponent(Backups.today(), isDirectory: true)
        guard !files.fileExists(atPath: data(of: day).path) else { return false }
        // Made aside and put in place whole: a copy cut short isn't one.
        let aside = Backups.folder.appendingPathComponent(".data.making", isDirectory: true)
        try? files.removeItem(at: aside)
        guard (try? files.createDirectory(at: aside, withIntermediateDirectories: true)) != nil else { return false }
        defer { try? files.removeItem(at: aside) }
        var copied = 0
        for name in (try? files.contentsOfDirectory(atPath: Store.folder.path)) ?? [] where keeps(name) || name == "canvas" {
            guard (try? files.copyItem(at: Store.file(name), to: aside.appendingPathComponent(name))) != nil else { return false }
            copied += 1
        }
        guard copied > 0, (try? files.createDirectory(at: day, withIntermediateDirectories: true)) != nil,
              (try? files.moveItem(at: aside, to: data(of: day))) != nil else { return false }
        Backups.prune()
        return true
    }

    /// The days there is something to go back to, newest first.
    static func days() -> [String] {
        Backups.lock.lock()
        defer { Backups.lock.unlock() }
        return Backups.dayFolders().filter { FileManager.default.fileExists(atPath: data(of: $0).path) }
            .map(\.lastPathComponent).reversed()
    }

    /// Pages taken out of history by hand: no copy still has them.
    static func forgetHistory() {
        Backups.lock.lock()
        defer { Backups.lock.unlock() }
        let files = FileManager.default
        for folder in Backups.dayFolders().map(data) + [before] {
            for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix("history") {
                try? files.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }

    /// A list of bookmarks whose profile is gone.
    static func forget(_ name: String) {
        for folder in Backups.dayFolders().map(data) + [before] {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    // MARK: going back to a day

    /// What a restore replaced: the last one's only.
    static var before: URL { Backups.folder.appendingPathComponent("before-restore", isDirectory: true) }
    private static var asked: URL { Store.file("restore-from.txt") }

    /// Said now, done as x starts again: files written over while they are
    /// open would be written back by whoever has them.
    static func ask(for day: String) -> Bool {
        guard days().contains(day) else { return false }
        return (try? Data(day.utf8).write(to: asked, options: .atomic)) != nil
    }

    /// At launch, before anything has read a file. Once, however it ends.
    static func finishRestore() {
        guard let said = try? Data(contentsOf: asked) else { return }
        let files = FileManager.default
        try? files.removeItem(at: asked)
        let day = String(decoding: said, as: UTF8.self)
        guard days().contains(day) else { return }
        let from = data(of: Backups.folder.appendingPathComponent(day, isDirectory: true))
        try? files.removeItem(at: before)
        guard (try? files.createDirectory(at: before, withIntermediateDirectories: true)) != nil else { return }
        for name in (try? files.contentsOfDirectory(atPath: from.path)) ?? [] where keeps(name) || name == "canvas" {
            let now = Store.file(name), kept = before.appendingPathComponent(name)
            // Nothing is replaced that couldn't be set aside first.
            if files.fileExists(atPath: now.path), (try? files.moveItem(at: now, to: kept)) == nil { continue }
            if (try? files.copyItem(at: from.appendingPathComponent(name), to: now)) == nil {
                try? files.moveItem(at: kept, to: now)
            }
        }
    }

    // MARK: every day

    @MainActor private static var timer: Timer?

    /// A little after launch, then looked at each hour, for a browser left
    /// open for days. Never in a test run.
    @MainActor static func start() {
        guard !Store.testing, timer == nil else { return }
        let look: @Sendable () -> Void = { DispatchQueue.global(qos: .utility).async { make() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: look)
        let hourly = Timer(timeInterval: 3600, repeats: true) { _ in look() }
        hourly.tolerance = 600
        RunLoop.main.add(hourly, forMode: .common)
        timer = hourly
    }

    @MainActor static func show() {
        try? FileManager.default.createDirectory(at: Backups.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([Backups.folder])
    }

    /// Settings › Restore…: which day, then x starts again.
    @MainActor static func choose(announcing browser: Browser) {
        let days = days()
        guard !days.isEmpty else {
            browser.announce(AppLocalization.text("No daily copies yet. The first is made within an hour."))
            return
        }
        let reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        reader.dateFormat = "yyyy-MM-dd"
        let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 280, height: 26), pullsDown: false)
        for day in days {
            picker.menu?.addItem(withTitle: reader.date(from: day)?.formatted(date: .complete, time: .omitted) ?? day,
                                 action: nil, keyEquivalent: "")
        }
        picker.selectItem(at: 0)
        let alert = NSAlert()
        alert.messageText = AppLocalization.text("Go back to an earlier day?")
        alert.informativeText = AppLocalization.text("History, bookmarks and canvases become what they were that day, and x restarts. What is there now is kept in Backups › before-restore until the next restore. Tabs, passwords and settings stay as they are.")
        alert.accessoryView = picker
        alert.addButton(withTitle: AppLocalization.text("Restore and Restart"))
        alert.addButton(withTitle: AppLocalization.text("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn, days.indices.contains(picker.indexOfSelectedItem) else { return }
        guard ask(for: days[picker.indexOfSelectedItem]) else {
            browser.announce(AppLocalization.text("Couldn't restore that copy"))
            return
        }
        Relaunch.relaunch()
    }
}
