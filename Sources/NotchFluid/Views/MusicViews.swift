import SwiftUI
import AppKit

/// Barra de progresso da música: arrastar ou clicar muda a posição.
struct SeekBar: View {
    var height: CGFloat = 5
    var timesBelow = false
    var fontSize: CGFloat = 10
    @ObservedObject private var p = NowPlayingService.shared
    @LState private var drag: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: p.isPlaying ? 0.5 : 3600)) { ctx in
            let pos = drag.map { $0 * p.duration } ?? p.position(at: ctx.date)
            let frac = p.duration > 0 ? pos / p.duration : 0
            if timesBelow {
                VStack(spacing: 8) { bar(frac); HStack { time(pos); Spacer(); time(p.duration - pos, minus: true) } }
            } else {
                HStack(spacing: 8) { time(pos); bar(frac); time(p.duration - pos, minus: true) }
            }
        }
        .opacity(p.duration > 0 ? 1 : 0)
    }

    private func bar(_ frac: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Capsule().fill(.white.opacity(drag == nil ? 0.92 : 1)).frame(width: max(height, g.size.width * min(max(frac, 0), 1)))
            }
            .frame(height: drag == nil ? height : height * 1.6)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag = min(max($0.location.x / g.size.width, 0), 1) }
                .onEnded { v in
                    p.seek(to: min(max(v.location.x / g.size.width, 0), 1) * p.duration)
                    drag = nil
                })
            .animation(.easeOut(duration: 0.15), value: drag == nil)
        }
        .frame(height: max(14, height * 1.6))
        .accessibilityElement().accessibilityLabel("Posição na música").accessibilityValue(Self.clock(frac * p.duration))
    }
    private func time(_ t: Double, minus: Bool = false) -> some View {
        Text((minus ? "−" : "") + Self.clock(t)).font(.system(size: fontSize, weight: .medium)).monospacedDigit()
            .foregroundStyle(.white.opacity(0.6)).fixedSize()
    }
    static func clock(_ t: Double) -> String {
        let s = max(0, Int(t)), h = s / 3600
        return h > 0 ? String(format: "%d:%02d:%02d", h, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct ArtworkView: View {
    @ObservedObject private var p = NowPlayingService.shared
    var body: some View {
        if let art = p.artwork { Image(nsImage: art).resizable().scaledToFill() }
        else if let ic = p.sourceIcon, p.hasTrack { Image(nsImage: ic).resizable().scaledToFit().padding(20) }
        else { Image(systemName: "music.note").font(.system(size: 34)).foregroundStyle(.white.opacity(0.45)) }
    }
}

enum MusicPanel: String, CaseIterable, Identifiable {
    case lyrics, queue, output
    var id: String { rawValue }
    var icon: String { switch self { case .lyrics: "quote.bubble"; case .queue: "list.bullet"; case .output: "airplay.audio" } }
    var title: String { switch self { case .lyrics: "Letra"; case .queue: "A seguir"; case .output: "Saída de som" } }
}

/// Mídia: capa, progresso, controles e um painel com letra, próximas músicas ou saída de som.
struct MediaModule: View {
    @ObservedObject var p = NowPlayingService.shared
    @AppStorage("musicPanel") private var panelID = "lyrics"
    @LState private var overArt = false

    var body: some View {
        HStack(spacing: 18) {
            ArtworkView()
                .frame(width: 158, height: 158)
                .background(Color.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    if overArt && p.hasTrack {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.black.opacity(0.45))
                            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
                        }
                        .transition(.opacity)
                    }
                }
                .shadow(color: p.artworkColor.opacity(0.4), radius: 16)
                .onHover { h in withAnimation(.easeOut(duration: 0.15)) { overArt = h } }
                .onTapGesture { FullscreenPlayer.shared.show() }
                .help("Abrir em tela cheia (⌥⌘P)")
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Marquee(text: p.hasTrack ? p.title : "Nada tocando", size: 16, weight: .bold, color: .white)
                        Marquee(text: p.hasTrack ? p.artist : "Dê play em qualquer app", size: 12, weight: .regular, color: .white.withAlphaComponent(0.6))
                    }
                    Spacer(minLength: 0)
                    if let ic = p.sourceIcon, p.hasTrack { Image(nsImage: ic).resizable().frame(width: 18, height: 18) }
                }
                Spacer(minLength: 0)
                SeekBar()
                HStack(spacing: 10) {
                    small("shuffle", "Aleatório") { p.send("shuffle") }
                    Spacer(minLength: 0)
                    GlassCircleButton(systemName: "backward.fill", size: 34) { p.send("previous") }
                    GlassCircleButton(systemName: p.isPlaying ? "pause.fill" : "play.fill", size: 44,
                                      tint: p.artworkColor.opacity(0.45)) { p.send("toggle") }
                    GlassCircleButton(systemName: "forward.fill", size: 34) { p.send("next") }
                    Spacer(minLength: 0)
                    small("arrow.up.left.and.arrow.down.right", "Tela cheia (⌥⌘P)") { FullscreenPlayer.shared.show() }
                }
                .disabled(!p.hasTrack).opacity(p.hasTrack ? 1 : 0.5)
            }
            .frame(width: 244, height: 158)
            VStack(spacing: 8) {
                PanelSwitch(selection: Binding(get: { MusicPanel(rawValue: panelID) ?? .lyrics }, set: { panelID = $0.rawValue }))
                Group {
                    switch MusicPanel(rawValue: panelID) ?? .lyrics {
                    case .lyrics: LyricsOrEmpty()
                    case .queue: QueueList()
                    case .output: OutputList()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(maxHeight: .infinity)
        .widgetCard(glow: true)
    }

    private func small(_ icon: String, _ help: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.65))
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle()).help(help).accessibilityLabel(help)
    }
}

private struct PanelSwitch: View {
    @Binding var selection: MusicPanel
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 0) {
            ForEach(MusicPanel.allCases) { m in
                let on = m == selection
                Button { withAnimation(Anim.tab) { selection = m } } label: {
                    HStack(spacing: 5) {
                        Image(systemName: m.icon)
                        if on { Text(m.title) }
                    }
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? .white : .white.opacity(0.6))
                    .padding(.horizontal, 11).frame(height: 24)
                    .background { if on { Capsule().fill(.white.opacity(0.17)).matchedGeometryEffect(id: "p", in: ns) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain).help(m.title).accessibilityLabel(m.title)
            }
        }
        .padding(2).background(Capsule().fill(.white.opacity(0.07)))
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct PanelEmpty: View {
    let icon: String, text: String
    var size: CGFloat = 12
    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: size * 1.8)).foregroundStyle(.white.opacity(0.35))
            Text(text).font(.system(size: size)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LyricsOrEmpty: View {
    @ObservedObject var lyrics = LyricsService.shared
    @ObservedObject var p = NowPlayingService.shared
    @ObservedObject var prefs = Prefs.shared
    var body: some View {
        if lyrics.available { LyricsPanel() }
        else if !prefs.onlineLyrics { PanelEmpty(icon: "quote.bubble", text: "A busca de letras está desligada em Ajustes › Privacidade.") }
        else { PanelEmpty(icon: "quote.bubble", text: lyrics.loading ? "Procurando a letra…" : (p.hasTrack ? "Sem letra para esta música." : "A letra aparece aqui.")) }
    }
}

/// Próximas músicas (ou o que já tocou, quando o player não informa a fila).
struct QueueList: View {
    var large = false
    @ObservedObject private var q = QueueService.shared
    @ObservedObject private var p = NowPlayingService.shared

    var body: some View {
        Group {
            if q.upNext.isEmpty && q.history.isEmpty {
                PanelEmpty(icon: "list.bullet", text: q.loading ? "Lendo a fila…" : (p.hasTrack ? "Este player não informa as próximas músicas ao macOS." : "A fila aparece quando algo estiver tocando."), size: large ? 15 : 12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: large ? 6 : 2) {
                        ForEach(q.upNext) { i in QueueRow(item: i, large: large) { q.play(i) } }
                        if q.upNext.isEmpty {
                            Text("Este player não informa a fila. Tocadas há pouco:")
                                .font(.system(size: large ? 13 : 10)).foregroundStyle(.white.opacity(0.5)).padding(.bottom, 2)
                            ForEach(q.history) { i in QueueRow(item: i, large: large, action: nil) }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .onAppear { q.acquire() }
        .onDisappear { q.release() }
    }
}

private struct QueueRow: View {
    let item: QueueItem
    let large: Bool
    let action: (() -> Void)?
    @LState private var over = false
    var body: some View {
        let s: CGFloat = large ? 44 : 28
        HStack(spacing: large ? 12 : 8) {
            Group {
                if let a = item.artwork { Image(nsImage: a).resizable().scaledToFill() }
                else { Image(systemName: "music.note").font(.system(size: s * 0.4)).foregroundStyle(.white.opacity(0.5)) }
            }
            .frame(width: s, height: s).background(.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: s * 0.2, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: large ? 15 : 12, weight: .semibold)).foregroundStyle(.white)
                Text(item.artist).font(.system(size: large ? 13 : 10)).foregroundStyle(.white.opacity(0.55))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if over, action != nil { Image(systemName: "play.fill").font(.system(size: large ? 13 : 10)).foregroundStyle(.white.opacity(0.8)) }
        }
        .padding(large ? 8 : 4)
        .background(RoundedRectangle(cornerRadius: large ? 14 : 9, style: .continuous).fill(.white.opacity(over && action != nil ? 0.1 : 0)))
        .contentShape(Rectangle())
        .onHover { over = $0 }
        .onTapGesture { action?() }
    }
}

/// Dispositivos de saída: clicar troca, arrastar na cápsula muda o volume daquele dispositivo.
struct OutputList: View {
    var large = false
    @ObservedObject private var out = AudioOutput.shared
    var body: some View {
        ScrollView {
            VStack(spacing: large ? 8 : 5) {
                ForEach(out.devices) { d in OutputRow(device: d, on: d.id == out.currentID, large: large) }
                Button {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!)
                    FullscreenPlayer.shared.hide()
                } label: {
                    Text("AirPlay e mais opções…").font(.system(size: large ? 13 : 11, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                        .frame(maxWidth: .infinity).padding(.vertical, 4).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .scrollIndicators(.never)
    }
}

private struct OutputRow: View {
    let device: OutputDevice
    let on: Bool
    let large: Bool
    @LState private var drag: Double?
    @ObservedObject private var batt = DeviceBattery.shared

    var body: some View {
        let v = drag ?? device.volume ?? 0
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(on ? 0.12 : 0.06))
                if device.volume != nil {
                    Rectangle().fill(.white.opacity(on ? 0.22 : 0.07)).frame(width: g.size.width * v)
                }
                HStack(spacing: 9) {
                    Image(systemName: device.icon).font(.system(size: large ? 16 : 13)).frame(width: large ? 26 : 20)
                    Text(device.name).font(.system(size: large ? 14 : 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    if drag != nil { Text("\(Int((v * 100).rounded()))%").font(.system(size: 11, weight: .semibold)).monospacedDigit() }
                    else if let b = batt.devices.first(where: { $0.name == device.name }) {
                        Text("\(b.percent)%").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                    }
                    if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                }
                .foregroundStyle(.white.opacity(on ? 1 : 0.8)).padding(.horizontal, 12)
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { e in
                    guard device.volume != nil else { return }
                    let n = min(max(e.location.x / g.size.width, 0), 1)
                    drag = n
                    AudioOutput.shared.setVolume(n, of: device.id)
                }
                .onEnded { _ in drag = nil })
            .simultaneousGesture(TapGesture().onEnded { AudioOutput.shared.select(device) })
        }
        .frame(height: large ? 44 : 32)
        .help(device.volume == nil ? "O volume deste dispositivo é controlado nele" : "Clique para usar, arraste para mudar o volume")
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .accessibilityAction { AudioOutput.shared.select(device) }
    }
}
