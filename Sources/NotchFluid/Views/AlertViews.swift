import SwiftUI
import AppKit

/// Conteúdo dos avisos no notch fechado (abaixo da faixa física).
struct AlertContent: View {
    let alert: NotchAlert
    var body: some View {
        Group {
            switch alert {
            case .level(let l, let v, let muted): LevelHUD(level: l, value: v, muted: muted).padding(.horizontal, 22)
            case .battery(let name, let icon, let pct, let detail, let low, let product):
                row(icon: icon, product: product, tint: low ? BatteryColor.low : BatteryColor.ok, title: name, detail: detail) {
                    HStack(spacing: 7) {
                        Text("\(pct)%").font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                        BatteryGlyph(percent: pct, low: low)
                    }
                }
            case .download(let url, let size): DownloadAlert(url: url, size: size).padding(.horizontal, 20)
            case .message(let m): MessageAlert(message: m).padding(.horizontal, 20)
            case .ask(let a): AgentAskView(ask: a).padding(.horizontal, 26)
            case .info(let icon, let hex, let title, let detail):
                row(icon: icon, tint: Color(hex: hex), title: title, detail: detail) { EmptyView() }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func row<T: View>(icon: String, product: Int? = nil, tint: Color, title: String, detail: String, @ViewBuilder _ trailing: () -> T) -> some View {
        HStack(spacing: 11) {
            if let product, DeviceArt.still(product) != nil {
                DeviceArtView(product: product, icon: icon, size: 46, spin: true).frame(width: 46, height: 40)
            } else {
                Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(tint)
                    .frame(width: 38, height: 38).background(Circle().fill(tint.opacity(0.16)))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 24)
    }
}

enum BatteryColor {
    static let ok = Color(red: 0.24, green: 0.86, blue: 0.42), low = Color(red: 1, green: 0.32, blue: 0.27)
}

struct BatteryGlyph: View {
    let percent: Int
    var low = false
    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.45), lineWidth: 1)
                RoundedRectangle(cornerRadius: 2.2, style: .continuous).fill(low ? BatteryColor.low : BatteryColor.ok)
                    .frame(width: max(2.5, 21 * CGFloat(min(max(percent, 0), 100)) / 100)).padding(2)
            }
            .frame(width: 25, height: 12)
            Capsule().fill(.white.opacity(0.45)).frame(width: 1.5, height: 4)
        }
    }
}

/// Volume e brilho: ícone, barra (em segmentos, como no Mac de antes, ou lisa) e porcentagem.
struct LevelHUD: View {
    let level: NotchAlert.Level
    let value: Double
    let muted: Bool
    var compact = false
    @ObservedObject private var prefs = Prefs.shared

    private var icon: String {
        if level == .brightness { return value < 0.35 ? "sun.min.fill" : "sun.max.fill" }
        if muted || value <= 0.001 { return "speaker.slash.fill" }
        return value < 0.34 ? "speaker.wave.1.fill" : (value < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
    }
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).frame(width: 22)
            if prefs.segmentedLevel {
                HStack(spacing: 2.5) {
                    ForEach(0..<16, id: \.self) { i in
                        let f = min(max(value * 16 - Double(i), 0), 1)
                        RoundedRectangle(cornerRadius: 1.6).fill(.white.opacity(0.16 + 0.84 * f))
                    }
                }
                .frame(height: 8)
            } else {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white).frame(width: g.size.width * min(max(value, 0), 1))
                    }
                }
                .frame(height: 6)
            }
            Text("\(Int((value * 100).rounded()))").font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.7)).frame(width: 24, alignment: .trailing)
        }
        .frame(height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level == .volume ? "Volume" : L("Brilho"))
        .accessibilityValue("\(Int((value * 100).rounded()))%")
    }
}

private struct DownloadAlert: View {
    let url: URL
    let size: Int64
    var body: some View {
        HStack(spacing: 11) {
            FileThumb(url: url, size: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text(url.lastPathComponent).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(1).truncationMode(.middle)
                Text("\(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) · \(url.deletingLastPathComponent().lastPathComponent)")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer(minLength: 6)
            GlassCircleButton(systemName: "folder", size: 28) {
                NSWorkspace.shared.activateFileViewerSelecting([url]); AlertCenter.shared.dismiss()
            }
            .help(L("Mostrar no Finder"))
            GlassCircleButton(systemName: "arrow.up.forward", size: 28) { NSWorkspace.shared.open(url); AlertCenter.shared.dismiss() }
                .help(L("Abrir"))
        }
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.activateFileViewerSelecting([url]); AlertCenter.shared.dismiss() }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
    }
}

/// Ícone do próprio app instalado; sem ele, um balão genérico.
struct AppIcon: View {
    let bundleID: String
    var body: some View {
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable()
        } else {
            Image(systemName: "message.fill").font(.system(size: 18)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Circle().fill(BatteryColor.ok.opacity(0.8)))
        }
    }
}

private struct MessageAlert: View {
    let message: IncomingMessage
    @ObservedObject private var center = AlertCenter.shared
    @LState private var text = ""
    @LState private var sending = false
    @LState private var canReply = true      // o aviso do macOS ainda aceita a resposta
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 11) {
                AppIcon(bundleID: message.bundleID).frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(message.sender).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(message.text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(center.replying ? 1 : 2)
                }
                Spacer(minLength: 6)
                if !center.replying {
                    GlassCircleButton(systemName: "arrowshape.turn.up.left.fill", size: 28) { reply() }.help(L("Responder"))
                }
                GlassCircleButton(systemName: "xmark", size: 28, iconSize: 10) { center.dismiss() }.help(L("Dispensar"))
            }
            .contentShape(Rectangle())
            .onTapGesture { if !center.replying { MessageBridge.shared.openApp(message.bundleID); center.dismiss() } }
            if center.replying {
                HStack(spacing: 8) {
                    TextField("", text: $text, prompt: Text(canReply ? L("Responder a \(message.sender)") : L("O aviso já sumiu: vou copiar e abrir a conversa")).foregroundStyle(.white.opacity(0.6)))
                        .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(.white)
                        .focused($focused)
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(Capsule().fill(.white.opacity(0.13)))
                        .onSubmit(send)
                        .onExitCommand { center.replying = false; MessageBridge.shared.release(message) }
                    GlassCircleButton(systemName: "arrow.up", size: 32, tint: Color.nfBlue.opacity(0.9), action: send)
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || sending)
                        .help(L("Enviar"))
                }
                .transition(.opacity)
            }
        }
        .onChange(of: message.id) { _, _ in text = ""; canReply = true }
        .onReceive(NotificationCenter.default.publisher(for: MessageBridge.testTap)) { n in if let t = n.object as? String { text = t; send() } else { reply() } }
    }

    private func reply() {
        Haptics.tap()
        withAnimation(Anim.peek) { center.replying = true }
        focusField()
        MessageBridge.shared.hold(message) { ok, typed in
            canReply = ok
            guard center.replying else { return }
            focusField()                                 // o aviso do macOS pega o teclado ao abrir o campo
            typed { text = $0 + text }
        }
    }
    private func focusField() {
        NSApp.windows.first { $0 is NotchPanel }?.makeKey()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { focused = true }
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !sending else { return }
        sending = true
        let app = MessageBridge.name(message.bundleID)
        MessageBridge.shared.reply(to: message, text: t) { r in
            sending = false; text = ""
            center.dismiss()
            switch r {
            case .sent: center.show(.info(icon: "checkmark", colorHex: "3DDB6B", title: L("Resposta enviada"), detail: "\(app) · \(message.sender)"))
            case .copied: center.show(.info(icon: "doc.on.clipboard", colorHex: "5AA6FF", title: L("Texto copiado"), detail: L("O \(app) não deixou responder daqui. A conversa foi aberta: é só colar.")))
            }
        }
    }
}

/// O mesmo aviso, em pílula, quando o notch está aberto.
struct AlertPill: View {
    @ObservedObject var center = AlertCenter.shared
    var body: some View {
        ZStack {
            if let a = center.current {
                content(a)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Capsule().fill(.black.opacity(0.82)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
                    .transition(.blurReplace)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .animation(Anim.tab, value: center.current == nil)
    }

    @ViewBuilder private func content(_ a: NotchAlert) -> some View {
        switch a {
        case .level(let l, let v, let m): LevelHUD(level: l, value: v, muted: m).frame(width: 230)
        case .battery(let n, let i, let p, let d, let low, _): line(i, low ? BatteryColor.low : BatteryColor.ok, "\(n) · \(p)%", d)
        case .download(let u, _): line("arrow.down.circle.fill", .nfBlue, u.lastPathComponent, L("Baixado"))
        case .message(let m): line("message.fill", BatteryColor.ok, m.sender, m.text)
        case .ask(let a): line("questionmark.bubble.fill", a.kind.color, L("\(a.kind.displayName) quer uma resposta"), L("Feche o notch para ver"))
        case .info(let i, let h, let t, let d): line(i, Color(hex: h), t, d)
        }
    }
    private func line(_ icon: String, _ c: Color, _ t: String, _ d: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).foregroundStyle(c)
            Text(t).foregroundStyle(.white)
            Text(d).foregroundStyle(.white.opacity(0.6))
        }
        .font(.system(size: 12, weight: .semibold)).lineLimit(1).frame(maxWidth: 420)
    }
}
