import AppKit

// Handoff, incoming only: a page handed off from your iPhone or another Mac
// opens here when Search is your default browser (Links.application(_:continue:)),
// only if it is an http or https address. Offering this Mac's page out was
// removed with the rest of the outgoing sync: the address of the page in
// front never leaves this Mac on its own.
@MainActor
enum Handoff {
    /// The page actually on screen, if it may be handed off: a web address, in
    /// a tab that keeps something and shares it with the profile. Never a
    /// private tab — one opened from a private one has its store without
    /// being marked shy, so the store is asked too — and never a space signed
    /// out of the others, whose pages stay out of everything else.
    static func address(of tab: Tab) -> URL? {
        let store = tab.store
        guard !tab.shy, store.isPersistent, Spaces.owner(of: store) == nil,
              let url = tab.committed, web(url)
        else { return nil }
        return url
    }

    /// A page handed off from another device, if it may be opened: only an
    /// http or https address, never a file, a script or another app's link.
    static func incoming(_ activity: NSUserActivity) -> URL? {
        incoming(type: activity.activityType, url: activity.webpageURL)
    }

    static func incoming(type: String, url: URL?) -> URL? {
        guard type == NSUserActivityTypeBrowsingWeb, let url, web(url), url.host?.isEmpty == false
        else { return nil }
        return url
    }

    private static func web(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return scheme == "http" || scheme == "https"
    }
}
