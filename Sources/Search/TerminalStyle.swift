import AppKit
import SwiftTerm
import SwiftUI

/// x: how a terminal looks (Settings › Browsing › Terminal). Dark unless
/// chosen: the room around a terminal was always black, while SwiftTerm's own
/// ground follows the Mac and could stand white in the middle of it.
enum TerminalTheme: String, CaseIterable {
    case dark, light, auto, solarized

    var title: String {
        switch self {
        case .dark: return "Dark"
        case .light: return "Light"
        case .auto: return "Automatic"
        case .solarized: return "Solarized"
        }
    }

    struct Colours {
        let ground: NSColor
        let ink: NSColor
        let caret: NSColor
        let ansi: [SwiftTerm.Color]
    }

    func colours(dark: Bool) -> Colours {
        switch self {
        case .dark: return Self.night
        case .light: return Self.day
        case .auto: return dark ? Self.night : Self.day
        case .solarized: return Self.solar
        }
    }

    private static func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    private static func ansi(_ hexes: [Int]) -> [SwiftTerm.Color] {
        hexes.map { SwiftTerm.Color(red8: UInt16($0 >> 16 & 255), green8: UInt16($0 >> 8 & 255), blue8: UInt16($0 & 255)) }
    }

    private static let night = Colours(ground: .black, ink: rgb(0xD6D6D6), caret: rgb(0xD6D6D6),
                                       ansi: SwiftTerm.Color.terminalAppColors)
    /// The usual sixteen are made for black: on white, yellow and white
    /// themselves vanish, so each is darkened until it reads.
    private static let day = Colours(ground: .white, ink: rgb(0x1F2328), caret: rgb(0x1F2328), ansi: ansi([
        0x24292F, 0xB3261E, 0x116329, 0x7A4E00, 0x0969DA, 0x8250DF, 0x1B7C83, 0x57606A,
        0x424A53, 0xA40E26, 0x1A7F37, 0x633C01, 0x218BFF, 0x9A4DDB, 0x2B7F86, 0x6E7781,
    ]))
    private static let solar = Colours(ground: rgb(0x002B36), ink: rgb(0x93A1A1), caret: rgb(0x93A1A1), ansi: ansi([
        0x073642, 0xDC322F, 0x859900, 0xB58900, 0x268BD2, 0xD33682, 0x2AA198, 0xEEE8D5,
        0x586E75, 0xCB4B16, 0x93A1A1, 0x839496, 0x6C9EF8, 0x6C71C4, 0x5FC4BC, 0xFDF6E3,
    ]))
}

struct TerminalStyle: Equatable {
    /// A font family, or empty for the system's own monospaced one.
    var family = ""
    var size = TerminalStyle.usualSize
    var theme = TerminalTheme.dark
    var dark = true

    static let usualSize: Double = 13
    static let sizes: ClosedRange<Double> = 8...32

    static func fitted(_ size: Double) -> Double {
        size.isFinite ? min(sizes.upperBound, max(sizes.lowerBound, size.rounded())) : usualSize
    }

    /// A family that has gone from the Mac falls back to the system's.
    var font: NSFont {
        let size = CGFloat(Self.fitted(size))
        guard !family.isEmpty,
              let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size), font.isFixedPitch
        else { return .monospacedSystemFont(ofSize: size, weight: .regular) }
        return font
    }

    var colours: TerminalTheme.Colours { theme.colours(dark: dark) }

    /// The Mac's fixed-width families, asked once: the picker draws often.
    @MainActor static let families: [String] = {
        let manager = NSFontManager.shared
        let names = manager.availableFontNames(with: .fixedPitchFontMask) ?? []
        return Array(Set(names.compactMap { NSFont(name: $0, size: 12)?.familyName }))
            .filter { !$0.hasPrefix(".") && manager.font(withFamily: $0, traits: [], weight: 5, size: 12)?.isFixedPitch == true }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }()
}

extension TerminalSession {
    /// Only what changed: a new font lays the whole screen out again.
    func wear(_ new: TerminalStyle) {
        let old = style
        guard new != old else { return }
        style = new
        if new.font != old?.font { view.font = new.font }
        if new.theme != old?.theme || (new.theme == .auto && new.dark != old?.dark) {
            let colours = new.colours
            view.nativeBackgroundColor = colours.ground
            view.nativeForegroundColor = colours.ink
            view.caretColor = colours.caret
            view.installColors(colours.ansi)
        }
    }

    /// SwiftTerm's own find bar over the terminal: ⌘F, ⌘G and ⇧⌘G.
    func find(_ action: NSTextFinder.Action) {
        let item = NSMenuItem()
        item.tag = action.rawValue
        view.performTextFinderAction(item)
    }
}

/// A terminal in its tab, with the room around it in the terminal's colour.
struct TerminalPane: View {
    let session: TerminalSession
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    let tab: Tab.ID
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = TerminalStyle(family: prefs.terminalFont, size: prefs.terminalSize, theme: prefs.terminalTheme, dark: scheme == .dark)
        TerminalTabView(session: session, browser: browser, tab: tab, style: style)
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 6, trailing: 8))
            .background(SwiftUI.Color(nsColor: style.colours.ground))
    }
}
