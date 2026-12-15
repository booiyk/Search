import Foundation

enum AppLocalization {
    /// The Mac's own language, as upstream had it: dates, numbers and
    /// language names follow the system, and the id catalog above
    /// serves an Indonesian Mac. A probe may pin it (SEARCH_LOCALE,
    /// split_view.py): the Python suites assert English strings, and
    /// the host Mac's language must not decide them.
    static let locale = ProcessInfo.processInfo.environment["SEARCH_LOCALE"].map { Locale(identifier: $0) } ?? Locale.current

    static func text(_ key: String) -> String {
        guard !key.isEmpty else { return key }
        // Only the id catalog ships, and the keys are the English
        // source: any other locale is served by the key itself.
        if locale.language.languageCode?.identifier != "id" { return key }
        return systemText(key)
    }

    /// The key as the bundle itself localizes it, which is what SwiftUI
    /// puts in the menu bar; text may be pinned to English for a probe.
    static func systemText(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    /// Substitute only the placeholders in the template. A URL, tab name or
    /// command can itself contain percent signs or look like a translation key.
    static func format(_ key: String, _ values: CustomStringConvertible...) -> String {
        var parts = text(key).components(separatedBy: "%@")
        if parts.count != values.count + 1 { parts = key.components(separatedBy: "%@") }
        return zip(values, parts.dropFirst()).reduce(parts[0]) { $0 + $1.0.description + $1.1 }
    }
}
