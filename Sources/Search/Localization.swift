import Foundation

enum AppLocalization {
    static let locale = Locale(identifier: "id_ID")

    static func text(_ key: String) -> String {
        guard !key.isEmpty else { return key }
        return Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    /// Substitute only the placeholders in the template. A URL, tab name or
    /// command can itself contain percent signs or look like a translation key.
    static func format(_ key: String, _ values: CustomStringConvertible...) -> String {
        var parts = text(key).components(separatedBy: "%@")
        if parts.count != values.count + 1 { parts = key.components(separatedBy: "%@") }
        return zip(values, parts.dropFirst()).reduce(parts[0]) { $0 + $1.0.description + $1.1 }
    }
}
