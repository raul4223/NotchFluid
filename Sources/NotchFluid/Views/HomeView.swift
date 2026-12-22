import SwiftUI

/// Recanto: widgets escolhidos pelo usuário (Prefs.homeWidgets), na ordem e largura dele.
/// O lápis no canto (aparece ao passar o mouse) abre a galeria para montar tudo.
struct HomeView: View {
    @ObservedObject var prefs = Prefs.shared
    @LState private var hovering = false

    var body: some View {
        let ws = prefs.homeWidgets
        Group { if ws.isEmpty { emptyState } else { widgets(ws) } }
            .animation(Anim.tab, value: prefs.homeWidgetIDs)
            .overlay(alignment: .bottomTrailing) {
                if !ws.isEmpty {
                    GlassCircleButton(systemName: "pencil", size: 24) { edit() }
                        .help(L("Montar o Recanto"))
                        .opacity(hovering ? 1 : 0).offset(x: 8, y: 8).animation(Anim.peek, value: hovering)
                }
            }
            .onHover { hovering = $0 }
            .contextMenu { Button(L("Montar o Recanto…")) { edit() } }
            .onReceive(NotificationCenter.default.publisher(for: .nfEditHome)) { _ in edit() }
    }
    private func edit() { Haptics.tap(); GalleryWindow.shared.show() }

    private func widgets(_ ws: [HomeWidget]) -> some View {
        GeometryReader { geo in
            let widths = HomeLayout.widths(ws, in: geo.size.width)
            HStack(spacing: HomeLayout.spacing) {
                ForEach(Array(ws.enumerated()), id: \.element) { i, w in
                    HomeWidgetView(widget: w)
                        .frame(width: widths[i])
                        .frame(maxHeight: .infinity)
                        .widgetCard(glow: true)
                        .staggerIn(i)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var emptyState: some View {
        Button { edit() } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").font(.system(size: 28))
                Text(L("Escolha o que mostrar no Recanto")).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(0.75))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.97))
    }
}

extension Notification.Name {
    /// Pede ao Recanto aberto para abrir a galeria (capturas/testes).
    static let nfEditHome = Notification.Name("nfEditHome")
}

/// O conteúdo de cada widget, sem o cartão.
struct HomeWidgetView: View {
    let widget: HomeWidget
    var body: some View {
        switch widget {
        case .notes: NotesWidget()
        case .mirror: MirrorWidget()
        case .timer: TimerWidget()
        case .media: HomeMediaCard()
        case .agents: HomeAgentsCard()
        case .calendar: HomeCalendarCard()
        case .system: HomeSystemCard()
        case .batteries: HomeBatteriesCard()
        case .downloads: HomeDownloadsCard()
        case .awake: HomeAwakeCard()
        }
    }
}

// MARK: - Cartões compactos

struct CardTitle: View {
    let widget: HomeWidget
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: widget.icon).foregroundStyle(widget.color)
            Text(widget.title).foregroundStyle(.white.opacity(0.85))
            Spacer(minLength: 0)
            if let trailing { Text(trailing).foregroundStyle(.white.opacity(0.45)) }
        }
        .font(.system(size: 11, weight: .semibold))
        .lineLimit(1)
    }
}

/// Mídia: capa, título/artista e controles.
struct HomeMediaCard: View {
    @ObservedObject var p = NowPlayingService.shared
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Group {
                    if let art = p.artwork { Image(nsImage: art).resizable().scaledToFill() }
                    else if let ic = p.sourceIcon { Image(nsImage: ic).resizable().scaledToFit().padding(12) }
                    else { Image(systemName: "music.note").font(.system(size: 26)).foregroundStyle(.white.opacity(0.5)) }
                }
                .frame(width: p.isVideo ? 104 : 76, height: 76)
                .background(Color.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: p.artworkColor.opacity(0.4), radius: 12)
                .onTapGesture { vm.select(.media) }
                .help(L("Abrir Mídia"))
                VStack(alignment: .leading, spacing: 4) {
                    Marquee(text: p.hasTrack ? p.title : L("Nada tocando"), size: 14, weight: .bold, color: .white)
                    Marquee(text: p.artist, size: 11, weight: .regular, color: .white.withAlphaComponent(0.6))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            SeekBar()
            HStack(spacing: 8) {
                small("list.bullet", L("A seguir")) { UserDefaults.standard.set("queue", forKey: "musicPanel"); vm.select(.media) }
                Spacer(minLength: 0)
                GlassCircleButton(systemName: "backward.fill", size: 30) { p.send("previous") }
                GlassCircleButton(systemName: p.isPlaying ? "pause.fill" : "play.fill", size: 38,
                                  tint: p.artworkColor.opacity(0.45)) { p.send("toggle") }
                GlassCircleButton(systemName: "forward.fill", size: 30) { p.send("next") }
                Spacer(minLength: 0)
                small("arrow.up.left.and.arrow.down.right", L("Tela cheia (⌥⌘P)")) { FullscreenPlayer.shared.show() }
            }
            .disabled(!p.hasTrack).opacity(p.hasTrack ? 1 : 0.5)
        }
        .padding(14)
    }
    private func small(_ i: String, _ h: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Image(systemName: i).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.65)).frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle()).help(h).accessibilityLabel(h)
    }
}

/// Agentes: quem está trabalhando agora (com o tempo) ou os últimos que terminaram.
struct HomeAgentsCard: View {
    @ObservedObject var agents = AgentMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardTitle(widget: .agents, trailing: agents.running.isEmpty ? nil : agents.running.count == 1 ? L("\(1) ativo") : L("\(agents.running.count) ativos"))
            if agents.running.isEmpty && agents.recent.isEmpty {
                Spacer(minLength: 0)
                Text(L("Nenhum agente trabalhando agora"))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(agents.running) { AgentRow(session: $0, compact: true) }
                        ForEach(agents.recent, id: \.session?.id) { f in if let s = f.session { AgentRow(session: s, finish: f, compact: true) } }
                    }
                }
                .scrollIndicators(.never)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
    }
}

