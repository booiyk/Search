import Foundation
import Security

/// This app's signing identity, for the checks that look for it: the AI
/// engine's downloaded model and a developer-tools package are each
/// accepted only under a Developer ID requirement for this team (the
/// updater that used to live here is gone; the checks stayed).
enum Signing {
    /// The team that signs x's releases.
    static let team = "7BYKA895MC"

    /// Developer ID for this team, and the identifier when given.
    static func developerID(team: String, identifier: String?) -> SecRequirement? {
        let text = "anchor apple generic" + (identifier.map { " and identifier \"\($0)\"" } ?? "")
            + " and certificate 1[field.1.2.840.113635.100.6.2.6]"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13]"
            + " and certificate leaf[subject.OU] = \"\(team)\""
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else { return nil }
        return requirement
    }

    /// A test run may fetch over plain http from its own feed (the
    /// developer-tools packages' download in DevToolsPackages).
    static var feedOverridden: Bool {
        Store.testing && ProcessInfo.processInfo.environment["SEARCH_FEED"] != nil
    }
}

/// What this app is: the version people read, and the build number.
enum AppVersion {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    static var build: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }
}
