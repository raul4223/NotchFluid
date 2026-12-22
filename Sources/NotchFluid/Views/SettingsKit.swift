import SwiftUI
import AppKit

// Peças dos Ajustes: cartões, chaves, barras e botões na cor da paleta escolhida.
// `Bubble.rim` é sempre claro e `Bubble.ink` sempre escuro, então o contraste vale para qualquer paleta.

private struct AttachedKey: ContainerValueKey { static let defaultValue = false }
extension ContainerValues {
    /// Linha que continua a de cima (explicação): não ganha divisória.
    var attached: Bool { get { self[AttachedKey.self] } set { self[AttachedKey.self] = newValue } }
}

/// Cartão com título em cima e divisórias finas entre as linhas.
struct SettingsCard<Content: View>: View {
    var title: String?
    @ViewBuilder let content: () -> Content
    init(_ title: String? = nil, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.content = content }

    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.62)).padding(.leading, 14)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: content()) { rows in
                    ForEach(rows) { row in
                        let attached = row.containerValues.attached, first = row.id == rows.first?.id
                        if !first && !attached { Rectangle().fill(.white.opacity(0.07)).frame(height: 1) }
                        row.frame(maxWidth: .infinity, minHeight: attached ? 0 : 24, alignment: .leading)
                            .padding(.top, attached && !first ? -4 : 9).padding(.bottom, 9)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 3)
            .background(shape.fill(.white.opacity(0.065)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.14), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
        }
    }
}

struct SettingsSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }
    private struct Row: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let on = configuration.isOn
            Button { Haptics.tap(); withAnimation(Anim.peek) { configuration.isOn.toggle() } } label: {
                HStack(spacing: 14) {
                    configuration.label.fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Capsule().fill(on ? AnyShapeStyle(Bubble.rim) : AnyShapeStyle(.white.opacity(0.16)))
                        .overlay(Capsule().strokeBorder(.white.opacity(on ? 0.3 : 0.12), lineWidth: 0.8))
                        .frame(width: 38, height: 22)
                        .overlay(alignment: on ? .trailing : .leading) {
                            Circle().fill(on ? Bubble.ink : .white.opacity(0.9)).frame(width: 16, height: 16).padding(3)
                        }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(enabled ? 1 : 0.4)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
        }
    }
}

struct SettingsButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, prominent: prominent) }
    private struct Face: View {
        let configuration: Configuration
        let prominent: Bool
        @Environment(\.isEnabled) private var enabled
        @LState private var over = false
        var body: some View {
            configuration.label
                .font(.system(size: 12.5, weight: .semibold)).lineLimit(1).fixedSize()
                .foregroundStyle(prominent ? Bubble.ink : .white)
                .padding(.horizontal, 14).frame(height: 28)
                .background(Capsule().fill(prominent ? AnyShapeStyle(Bubble.rim.opacity(over ? 1 : 0.92)) : AnyShapeStyle(.white.opacity(over ? 0.2 : 0.12))))
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
                .animation(Anim.peek, value: configuration.isPressed)
                .opacity(enabled ? 1 : 0.4)
                .onHover { over = $0 }
        }
    }
}

/// Barra deslizante: arraste, clique em qualquer ponto ou use as setas do teclado.
struct SettingsSlider: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var onEnd: () -> Void = {}
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled
    private let knob: CGFloat = 16

    private func set(_ v: Double) { value = min(max(v, range.lowerBound), range.upperBound) }
    private func step(_ d: Double) { set(value + d * (range.upperBound - range.lowerBound) / 20); onEnd() }

    var body: some View {
        GeometryReader { g in
            let span = max(g.size.width - knob, 1)
            let x = span * (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.14)).frame(height: 5)
                Capsule().fill(Bubble.rim).frame(width: x + knob / 2, height: 5)
                Circle().fill(.white).frame(width: knob, height: knob).shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .overlay { if focused { Circle().strokeBorder(Bubble.rim, lineWidth: 2).padding(-4) } }
                    .offset(x: x)
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { set(range.lowerBound + Double(($0.location.x - knob / 2) / span) * (range.upperBound - range.lowerBound)) }
                .onEnded { _ in onEnd() })
            .allowsWindowActivationEvents(true)      // o primeiro arraste já vale, mesmo com a janela inativa
        }
        .frame(height: 22).opacity(enabled ? 1 : 0.4)
        .focusable(enabled, interactions: .activate).focused($focused).focusEffectDisabled()
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .accessibilityRepresentation { Slider(value: $value, in: range) { Text(title) } }
    }
}

/// Seletor em cápsula com a escolha deslizando.
struct SettingsSegmented<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var selection: T
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { v, t in
                Button { Haptics.tap(); withAnimation(Anim.tab) { selection = v } } label: {
                    Text(t).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(selection == v ? .white : .white.opacity(0.62))
                        .padding(.horizontal, 14).frame(height: 26)
                        .background { if selection == v { Capsule().fill(.white.opacity(0.2)).matchedGeometryEffect(id: "seg", in: ns) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(selection == v ? .isSelected : [])
            }
        }
        .padding(2).background(Capsule().fill(.black.opacity(0.25)))
    }
}

/// Notch em miniatura que responde na hora a cor, vidro, cantos e fluidez. Clique para ver a abertura.
struct NotchPreview: View {
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LState private var open = true
    /// Papel de parede discreto: azul claro, que deixa ver o preto, a transparência e a borda em qualquer paleta.
    static let wall = [Color(red: 0.78, green: 0.87, blue: 0.96), Color(red: 0.60, green: 0.74, blue: 0.90)]
    /// Muda quando a pessoa solta a barra de fluidez: repete a abertura.
    let replay: Int

    var body: some View {
        let shape = NotchShape(topRadius: open ? 16 * prefs.roundness : 0, bottomRadius: open ? 34 * prefs.roundness : 8)
        ZStack(alignment: .top) {
            LinearGradient(colors: Self.wall, startPoint: .topLeading, endPoint: .bottomTrailing)
            ZStack(alignment: .bottom) {
                if prefs.glassStyle == .frosted { shape.fill(Color(white: 0.45).opacity(0.75 * (1 - prefs.transparency * 0.5))) }
                shape.fill(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
                shape.stroke(LinearGradient(colors: [Bubble.rim.opacity(0), Bubble.rim], startPoint: .top, endPoint: .bottom), lineWidth: 1.4)
                HStack(spacing: 8) {
                    ForEach(prefs.homeWidgets.prefix(4)) { w in
                        GlyphIcon(w.glyph, size: 20).foregroundStyle(.white.opacity(0.92))
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.black.opacity(0.16)))
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.white.opacity(0.1)))
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 17).opacity(open ? 1 : 0)
            }
            .frame(width: open ? 360 : 104, height: open ? 106 : 20)
        }
        .frame(maxWidth: .infinity).frame(height: 132)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: play)
        .onChange(of: replay) { _, _ in play() }
        .accessibilityHidden(true)
    }

    private var stops: [Gradient.Stop] {
        let solid = 1 - prefs.transparency
        switch prefs.glassStyle {
        case .dynamic:
            let end = 0.2 + 0.6 * prefs.glassDepth, soft = 0.1 + 0.5 * prefs.glassSoftness
            return [.init(color: .black, location: 0), .init(color: .black, location: max(0.18, end - soft)),
                    .init(color: Bubble.navy.opacity(0.15 + 0.8 * solid), location: min(1, end + soft * 0.5)), .init(color: Bubble.navy.opacity(0.05 + 0.85 * solid), location: 1)]
        case .clear, .frosted:
            return [.init(color: .black, location: 0), .init(color: .black, location: 0.18),
                    .init(color: Bubble.ink.opacity(0.2 + 0.75 * solid), location: 0.42), .init(color: Bubble.navy.opacity(0.1 + 0.8 * solid), location: 1)]
        }
    }

    private func play() {
        guard !reduceMotion, open else { return }
        withAnimation(Anim.close) { open = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { withAnimation(Anim.open) { open = true } }
    }
}

/// Fundo da janela: desfoque do que está atrás, tingido pela paleta, com a borda acesa do notch.
struct SettingsBackdrop: View {
    @ObservedObject private var prefs = Prefs.shared
    static let radius: CGFloat = 26
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        ZStack {
            BehindWindowBlur()
            LinearGradient(stops: [.init(color: .black.opacity(0.9), location: 0), .init(color: Bubble.ink.opacity(0.88), location: 0.3), .init(color: Bubble.navy.opacity(0.82), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            shape.strokeBorder(LinearGradient(colors: [Bubble.rim.opacity(0.22), Bubble.rim.opacity(0.75)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2)
        }
        .clipShape(shape)
    }
}

private struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active
        // o desfoque é feito pelo sistema e ignora o recorte do SwiftUI: os cantos vêm daqui
        let r = SettingsBackdrop.radius, s = r * 2 + 1
        let mask = NSImage(size: NSSize(width: s, height: s), flipped: false) { NSColor.black.setFill(); NSBezierPath(roundedRect: $0, xRadius: r, yRadius: r).fill(); return true }
        mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r); mask.resizingMode = .stretch
        v.maskImage = mask
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Abre o painel de cores do macOS e repassa cada escolha.
final class ColorPick: NSObject {
    static let shared = ColorPick()
    func open() {
        let p = NSColorPanel.shared
        p.showsAlpha = false
        p.setTarget(nil); p.setAction(nil)      // definir a cor inicial não conta como escolha
        p.color = NSColor(hex: Prefs.shared.customColorHex) ?? .systemBlue
        p.setTarget(self); p.setAction(#selector(changed(_:)))
        p.makeKeyAndOrderFront(nil)
    }
    func close() { if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.setTarget(nil); NSColorPanel.shared.orderOut(nil) } }
    @objc private func changed(_ p: NSColorPanel) { Prefs.shared.customColorHex = p.color.hexString; Prefs.shared.paletteID = "custom" }
}

extension HomeWidget {
    var glyph: Glyph {
        switch self {
        case .notes: .notes; case .mirror: .mirror; case .timer: .timer; case .media: .music; case .agents: .agents
        case .calendar: .calendar; case .system: .system; case .batteries: .batteries; case .downloads: .downloads; case .awake: .awake
        }
    }
}
