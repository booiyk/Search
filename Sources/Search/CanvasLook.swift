import AppKit
import SwiftUI

// How the canvas looks. The cards are solid and neutral, the controls over
// them glass, and colour means one thing: what an agent is doing. A folder's
// own colour stays on its icon.

enum CanvasStyle {
    /// Urutan warna mengikuti indeks yang disimpan bersama folder: hijau
    /// tosca, ungu, oranye, biru, merah muda, kuning, hijau, nila. Sama
    /// terangnya, supaya tidak ada folder yang lebih menonjol.
    static let palette: [Color] = [
        Color(red: 0.36, green: 0.72, blue: 0.64),
        Color(red: 0.66, green: 0.58, blue: 0.86),
        Color(red: 0.86, green: 0.62, blue: 0.40),
        Color(red: 0.42, green: 0.64, blue: 0.88),
        Color(red: 0.86, green: 0.52, blue: 0.60),
        Color(red: 0.78, green: 0.70, blue: 0.40),
        Color(red: 0.54, green: 0.72, blue: 0.46),
        Color(red: 0.54, green: 0.58, blue: 0.86),
    ]

    static let cornerRadius: CGFloat = 16
    static let headerHeight: CGFloat = 60
    static let bodyPad: CGFloat = 8
    static let rowHeight: CGFloat = 29
    static let socketSize: CGFloat = 9
    static let folderWidth: CGFloat = 200
    static let folderHeight: CGFloat = 84
    static let agentWidth: CGFloat = 212
    static let barHeight: CGFloat = 38
    static let gridStep: CGFloat = 22
    /// Jarak baris pertama di node agen dari sisi atas node.
    static var agentRowsTop: CGFloat { headerHeight + bodyPad }
    static func agentHeight(rows: Int) -> CGFloat {
        agentRowsTop + CGFloat(max(rows, 1)) * rowHeight + bodyPad
    }

    /// Dots closer than this are doubled up as the board is made smaller.
    static func gridStep(at zoom: CGFloat) -> CGFloat {
        let step = gridStep * zoom
        return step < 14 ? step * 2 : step
    }
}

extension CanvasAgent {
    var symbol: String {
        switch self {
        case .codex: return "chevron.left.forwardslash.chevron.right"
        case .claude: return "asterisk"
        // Not "terminal", which is a shell with no agent in it.
        case .opencode: return "curlybraces"
        case .custom: return "command"
        }
    }
}

extension Color {
    /// Words about an agent that waits: orange, dark enough to read on white.
    static let asking = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemOrange : NSColor(srgbRed: 0.70, green: 0.34, blue: 0, alpha: 1)
    })
}

extension AgentActivity {
    /// The one said for a folder with several agents: a question first.
    var weight: Int {
        switch self {
        case .waiting: return 4
        case .error: return 3
        case .working: return 2
        case .done: return 1
        case .ready: return 0
        }
    }

    /// On a cable and its ends. An agent at rest at its prompt has none.
    var cableColour: Color? { self == .ready ? nil : colour }
}

// MARK: - the ground

/// The light the cards stand in. It stays while the board moves over it.
struct CanvasBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        GeometryReader { room in
            Palette.frame.overlay {
                RadialGradient(colors: [.white.opacity(dark ? 0.055 : 0.9), .clear], center: UnitPoint(x: 0.5, y: 0.42),
                               startRadius: 0, endRadius: max(room.size.width, room.size.height) * 0.62)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The dots, fixed to the board and brightest round its heart. One dot, said
/// again by the window server: nothing is drawn, or kept in memory, however
/// large the board has become, and nothing runs as it scrolls.
struct CanvasGrid: NSViewRepresentable {
    let zoom: CGFloat

    func makeNSView(context: Context) -> GridView { GridView() }
    func updateNSView(_ view: GridView, context: Context) {
        view.show(step: CanvasStyle.gridStep(at: zoom), dark: context.environment.colorScheme == .dark)
    }

    final class GridView: NSView {
        private let rows = CAReplicatorLayer(), row = CAReplicatorLayer(), dot = CALayer(), fade = CAGradientLayer()
        private var step = CanvasStyle.gridStep
        override var isFlipped: Bool { true }

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            dot.bounds = CGRect(x: 0, y: 0, width: 1.5, height: 1.5)
            dot.cornerRadius = 0.75
            row.addSublayer(dot)
            rows.addSublayer(row)
            fade.type = .radial
            fade.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.black.withAlphaComponent(0.25).cgColor]
            fade.locations = [0, 0.2, 1]
            fade.startPoint = CGPoint(x: 0.5, y: 0.5)
            fade.endPoint = CGPoint(x: 1, y: 1)
            rows.mask = fade
            layer?.addSublayer(rows)
            setAccessibilityElement(false)
        }

        required init?(coder: NSCoder) { fatalError("made in code") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(step: CGFloat, dark: Bool) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dot.backgroundColor = NSColor(white: dark ? 1 : 0, alpha: dark ? 0.17 : 0.16).cgColor
            CATransaction.commit()
            guard step != self.step else { return }
            self.step = step
            needsLayout = true
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            // Counted from the middle, which is the one point a zoom keeps.
            func places(_ length: CGFloat) -> (first: CGFloat, count: Int) {
                let before = (length / 2 / step).rounded(.down)
                return (length / 2 - before * step, Int(before) * 2 + 1)
            }
            let across = places(bounds.width), down = places(bounds.height)
            rows.frame = bounds
            fade.frame = bounds
            row.frame = bounds
            dot.position = CGPoint(x: across.first, y: down.first)
            row.instanceCount = across.count
            row.instanceTransform = CATransform3DMakeTranslation(step, 0, 0)
            rows.instanceCount = down.count
            rows.instanceTransform = CATransform3DMakeTranslation(0, step, 0)
        }
    }
}

// MARK: - cards and bars

/// What a card is made of. `asks`: an agent in it waits for you.
struct CanvasCard: ViewModifier {
    var radius = CanvasStyle.cornerRadius
    var hovered = false
    var asks = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        let edge: [Color] = dark ? [.white.opacity(hovered ? 0.30 : 0.17), .white.opacity(hovered ? 0.14 : 0.055)]
                                 : [.black.opacity(hovered ? 0.16 : 0.07), .black.opacity(hovered ? 0.20 : 0.11)]
        content
            .background {
                shape
                    .fill(LinearGradient(colors: dark ? [Color(white: 0.170), Color(white: 0.130)] : [.white, Color(white: 0.985)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(shape.strokeBorder(LinearGradient(colors: edge, startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .overlay { if asks { shape.strokeBorder(Color.orange.opacity(0.75), lineWidth: 1.25) } }
                    .shadow(color: asks ? .orange.opacity(dark ? 0.22 : 0.18) : .clear, radius: 14)
                    .shadow(color: .black.opacity(dark ? 0.5 : 0.06), radius: 1, y: 1)
                    .shadow(color: .black.opacity(dark ? 0.38 : 0.09), radius: hovered ? 24 : 16, y: hovered ? 14 : 9)
                    .animation(Motion.reduced ? nil : .easeOut(duration: 0.18), value: hovered)
                    .animation(Motion.reduced ? nil : .easeOut(duration: 0.25), value: asks)
                    .allowsHitTesting(false)
            }
            .contentShape(shape)
    }
}

/// The controls over the board.
struct CanvasBar<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        let radius = CanvasStyle.barHeight / 2
        // Liquid Glass draws its own edge; the frosted and the solid have none.
        let edged = if #available(macOS 26, *) { solid } else { true }
        HStack(spacing: 4, content: content)
            .font(.system(size: 12.5, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(height: CanvasStyle.barHeight)
            .background {
                PanelGround(glassy: !solid, style: .liquid, cornerRadius: radius)
                    .overlay(Capsule().strokeBorder(.primary.opacity(edged ? 0.10 : 0), lineWidth: 1))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0.08), radius: 12, y: 5)
                    .allowsHitTesting(false)
            }
            .contentShape(Capsule())
    }
}

struct CanvasBarRule: View {
    var body: some View { Rectangle().fill(.primary.opacity(0.12)).frame(width: 1, height: 16) }
}

/// A picture to press in a bar.
struct CanvasBarButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 28, height: 28)
                .background(.primary.opacity(hovered && enabled ? 0.09 : 0), in: Circle())
                .opacity(enabled ? 0.85 : 0.3)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - the pieces

/// The main agent's icon: ink on the ground, or the ground on ink.
struct AgentIcon: View {
    let agent: CanvasAgent
    let size: CGFloat

    var body: some View {
        Image(systemName: agent.symbol)
            .font(.system(size: size * (agent == .codex ? 0.36 : 0.46), weight: .bold))
            .foregroundStyle(Palette.ground)
            .frame(width: size, height: size)
            .background(Palette.ink.gradient, in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct FolderIcon: View {
    let colour: Color

    var body: some View {
        Image(systemName: "folder.fill")
            .font(.system(size: 14.5))
            .foregroundStyle(colour)
            .frame(width: 32, height: 32)
            .background(colour.opacity(0.15), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Where a cable goes in: hollow with none, grey at rest, otherwise in the
/// colour of what the agent is doing.
struct Socket: View {
    var colour: Color?
    var filled = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        Circle()
            .fill(filled ? colour ?? Color(white: dark ? 0.50 : 0.62) : Palette.ground)
            .overlay(Circle().strokeBorder(filled ? Color(white: dark ? 0.13 : 1) : Color(white: dark ? 0.42 : 0.70), lineWidth: 1.75))
            .frame(width: CanvasStyle.socketSize, height: CanvasStyle.socketSize)
    }
}

/// Lights going down a cable from the main agent while the one at its end
/// works. The window server moves them: nothing here is drawn again for it.
struct CableLight: NSViewRepresentable {
    let path: CGPath
    let colour: NSColor

    func makeNSView(context: Context) -> LightView { LightView() }
    func updateNSView(_ view: LightView, context: Context) { view.show(path, colour) }

    final class LightView: NSView {
        private let lights = [CAGradientLayer(), CAGradientLayer()]
        private var path: CGPath?
        /// Counted from here each time: a card being dragged moves its cable
        /// under the lights without sending them back to the start.
        private let began = CACurrentMediaTime()
        override var isFlipped: Bool { true }

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            for light in lights {
                light.type = .radial
                light.startPoint = CGPoint(x: 0.5, y: 0.5)
                light.endPoint = CGPoint(x: 1, y: 1)
                light.locations = [0, 0.28, 1]
                light.bounds = CGRect(x: 0, y: 0, width: 13, height: 13)
                light.opacity = 0
                layer?.addSublayer(light)
            }
        }

        required init?(coder: NSCoder) { fatalError("made in code") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// A window put away and brought back has dropped its animations.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { run() }
        }

        func show(_ path: CGPath, _ colour: NSColor) {
            for light in lights {
                light.colors = [NSColor.white.cgColor, colour.cgColor, colour.withAlphaComponent(0).cgColor]
            }
            guard path != self.path else { return }
            self.path = path
            run()
        }

        private func run() {
            guard let path, window != nil else { return }
            let time = 2.4, start = layer?.convertTime(began, from: nil) ?? 0
            for (index, light) in lights.enumerated() {
                let along = CAKeyframeAnimation(keyPath: "position")
                along.path = path
                along.calculationMode = .paced
                let seen = CAKeyframeAnimation(keyPath: "opacity")
                seen.values = [0, 1, 1, 0]
                seen.keyTimes = [0, 0.14, 0.86, 1]
                let both = CAAnimationGroup()
                both.animations = [along, seen]
                both.duration = time
                both.repeatCount = .infinity
                both.beginTime = start - time * Double(index) / Double(lights.count)
                both.isRemovedOnCompletion = false
                both.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
                light.add(both, forKey: "along")
            }
        }
    }
}
