import SwiftUI
import AppKit

/// Escolhe a view do módulo atual.
struct ModuleView: View {
    let tab: NotchTab
    var body: some View {
        switch tab {
        case .media: MediaModule()
        case .system: SystemModule()
        case .calendar: CalendarModule()
        case .notifications: NotificationsModule()
        case .timer: TimerModule()
        case .downloads: DownloadsModule()
        case .agents: AgentsModule()
        case .observe: ObserveModule()
        default: EmptyView()
        }
    }
}

struct ModuleTitle: View {
    let module: NotchModule
    var trailing: AnyView? = nil
    var body: some View {
        HStack(spacing: 6) {
            NotchIcon(module.icon, size: 12, weight: .semibold).foregroundStyle(module.color)
            Text(module.title).foregroundStyle(.white)
            Spacer()
            if let trailing { trailing }
        }
        .font(.system(size: 12, weight: .semibold))
    }
}

// MARK: - Letra (o módulo Mídia fica em Views/MusicViews.swift)

/// Letra: sincronizada (linha atual em destaque, rola sozinha) ou simples (rolável).
struct LyricsPanel: View {
    @ObservedObject var lyrics = LyricsService.shared
    @ObservedObject var p = NowPlayingService.shared
    @ObservedObject private var follow = LyricFollower.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FollowNote()
            text
        }
    }
    @ViewBuilder private var text: some View {
        if !lyrics.synced, let s = follow.shown {
            SyncedLines(lines: s.lines, current: s.current, color: p.artworkColor).equatable()
        } else if !lyrics.available, !follow.draft.isEmpty {
            DraftLines(lines: follow.draft, size: 13)
        } else if lyrics.synced {
            TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                let idx = lyrics.index(at: p.position(at: ctx.date)) ?? -1
                SyncedLines(lines: lyrics.lines, current: idx, color: p.artworkColor).equatable()
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { _, l in
                        Text(l.text.isEmpty ? " " : l.text).font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        }
    }
}

/// Aviso curto acima da letra que ainda está sendo sincronizada pelo som (beta).
struct FollowNote: View {
    var size: CGFloat = 10.5
    @ObservedObject private var follow = LyricFollower.shared
    @ObservedObject private var lyrics = LyricsService.shared
    @LState private var asking = CommandLine.arguments.contains("--test-asking")
    var body: some View {
        Group {
            if lyrics.own || follow.shown != nil || lyrics.waiting { mine }
            else if lyrics.declined { HStack(spacing: 14) { AllowLyricsButton(size: size); PasteLyricsButton(size: size) } }
            else { HStack(spacing: 14) { state; SwitchLyricsButton(size: size); PasteLyricsButton(size: size, other: lyrics.available) } }
        }
        .onChange(of: lyrics.own) { _, on in if !on { asking = false } }
    }
    /// A letra na tela foi feita pelo app: dá para apagar ali mesmo.
    private var mine: some View {
        HStack(spacing: 8) {
            if asking {
                label("trash", L("Apagar esta letra?"))
                Button(L("Apagar")) { asking = false; lyrics.discardOwn() }.foregroundStyle(.red)
                Button(L("Cancelar")) { asking = false }.foregroundStyle(.white.opacity(0.7))
            } else {
                if lyrics.waiting { waiting } else { label("waveform", lyrics.pasted ? L("Letra colada por você") : lyrics.corrected ? L("Letra corrigida por você") : L("Beta · letra feita pelo app")) }
                SwitchLyricsButton(size: size)
                if lyrics.waiting { PasteLyricsButton(size: size, icon: true) }
                if lyrics.own {
                    Button { lyrics.edit(); FullscreenPlayer.shared.show() } label: { Image(systemName: "pencil").foregroundStyle(.white.opacity(0.6)).padding(4).contentShape(Rectangle()) }
                        .help(L("Corrigir a letra")).accessibilityLabel(L("Corrigir a letra"))
                }
                Button { asking = true } label: { Image(systemName: "trash").foregroundStyle(.white.opacity(0.6)).padding(4).contentShape(Rectangle()) }
                    .help(L("Apagar esta letra")).accessibilityLabel(L("Apagar esta letra"))
            }
        }
        .buttonStyle(.plain).font(.system(size: size, weight: .semibold)).frame(height: size + 8)
    }
    /// Colada, mas ainda sem tempo.
    @ViewBuilder private var waiting: some View {
        if follow.status != .idle { state }
        else if lyrics.unfit { label("exclamationmark.circle", L("Não consegui encaixar a sua letra na música")) }
        else { label("waveform", Prefs.shared.lyricFollow ? L("Sua letra · toque do começo ao fim para sincronizar") : L("Letra colada por você")) }
    }
    @ViewBuilder private var state: some View {
        switch follow.status {
        case .idle: EmptyView()
        case .listening: label("waveform", lyrics.available ? L("Beta · sincronizando a letra") : L("Beta · criando a letra para a próxima vez"))
        case .needsLanguage(let n):
            Button { follow.downloadLanguage() } label: { label("arrow.down.circle", L("Baixar \(n) para acompanhar a letra")).underline() }.buttonStyle(.plain)
        case .downloading(let n): label("arrow.down.circle", L("Baixando \(n)…"))
        }
    }
    private func label(_ icon: String, _ t: String) -> Text {
        Text("\(Image(systemName: icon)) \(t)").font(.system(size: size, weight: .medium)).foregroundStyle(.white.opacity(0.5))
    }
}

/// A música tem a letra da pessoa e a sincronizada da internet: troca uma pela outra.
struct SwitchLyricsButton: View {
    var size: CGFloat = 10.5
    @ObservedObject private var lyrics = LyricsService.shared
    var body: some View {
        if lyrics.hasOther {
            Button { lyrics.switchVersion() } label: {
                Text("\(Image(systemName: "arrow.left.arrow.right")) \(lyrics.own ? L("Usar a da internet") : L("Usar a minha letra"))").underline()
                    .font(.system(size: size, weight: .medium)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            .buttonStyle(.plain)
        }
    }
}

/// Depois de apagar: pedir para o app criar de novo.
struct AllowLyricsButton: View {
    var size: CGFloat = 10.5
    var body: some View {
        Button { LyricsService.shared.allowOwn() } label: {
            Text("\(Image(systemName: "arrow.counterclockwise")) \(L("Criar a letra na próxima vez"))").underline()
                .font(.system(size: size, weight: .medium)).foregroundStyle(.white.opacity(0.55))
        }
        .buttonStyle(.plain)
    }
}

/// Colar a letra inteira; abre na tela cheia.
struct PasteLyricsButton: View {
    var size: CGFloat = 10.5, other = false, icon = false
    @ObservedObject private var lyrics = LyricsService.shared
    var body: some View {
        if lyrics.canPaste {
            let t = other ? L("Colar outra letra") : L("Colar a letra")
            Button { lyrics.paste(); FullscreenPlayer.shared.show() } label: {
                if icon { Image(systemName: "pencil").foregroundStyle(.white.opacity(0.6)).padding(4).contentShape(Rectangle()) }
                else { Text("\(Image(systemName: "doc.on.clipboard")) \(t)").underline().font(.system(size: size, weight: .medium)).foregroundStyle(.white.opacity(0.55)).lineLimit(1) }
            }
            .buttonStyle(.plain).help(t).accessibilityLabel(t)
        }
    }
}

/// A letra nascendo: o que já foi ouvido, com o mais recente embaixo. Sem linha atual, porque chega atrasada.
struct DraftLines: View {
    let lines: [String], size: CGFloat
    var bottom: CGFloat = 4          // folga para o verso mais novo não cair na faixa que esmaece
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: size * 0.4) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    Text(l).font(.system(size: size, weight: .semibold)).italic().foregroundStyle(.white.opacity(0.6)).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, size * 0.6).padding(.bottom, bottom)
        }
        .scrollIndicators(.never).defaultScrollAnchor(.bottom)
    }
}

/// 5 linhas em volta da atual; só re-renderiza quando a linha muda (Equatable).
private struct SyncedLines: View, Equatable {
    let lines: [LyricLine]
    let current: Int
    let color: Color
    static func == (a: Self, b: Self) -> Bool { a.current == b.current && a.lines == b.lines }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(max(current - 1, 0)...min(max(current + 3, 0), max(lines.count - 1, 0)), id: \.self) { i in
                let on = i == current
                Text(lines.indices.contains(i) ? lines[i].text : "")
                    .font(.system(size: on ? 17 : 13, weight: on ? .bold : .medium)).italic(lines.indices.contains(i) && lines[i].guessed)
                    .foregroundStyle(on ? .white : .white.opacity(i < current ? 0.3 : 0.5))
                    .shadow(color: on ? color.opacity(0.6) : .clear, radius: 8)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(i)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                            removal: .move(edge: .top).combined(with: .opacity)))
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
        .animation(Anim.tab, value: current)
        .clipped()
    }
}

// MARK: - Sistema

struct SystemModule: View {
    @ObservedObject var s = SystemStats.shared
    var body: some View {
        HStack(spacing: 12) {
            gauge("CPU", s.cpu, String(format: "%.0f%%", s.cpu * 100), Color(red: 0.4, green: 0.8, blue: 1))
            gauge(L("Memória"), s.memory, String(format: "%.1f GB", s.memoryUsedGB), Color(red: 0.75, green: 0.55, blue: 1))
            if let b = s.battery {
                gauge(s.charging ? L("Bateria ⚡︎") : L("Bateria"), b, String(format: "%.0f%%", b * 100),
                      b < 0.2 ? .red : Color(red: 0.35, green: 0.9, blue: 0.5))
            }
            gauge(L("Disco livre"), s.diskFree, String(format: "%.0f GB", s.diskFreeGB), Color(red: 1, green: 0.75, blue: 0.3))
            VStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 22)).foregroundStyle(.white.opacity(0.8))
                Text(uptime(s.uptime)).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text(L("Ligado há")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).widgetCard()
        }
        .onAppear { s.acquire() }
        .onDisappear { s.release() }
    }

    func gauge(_ label: String, _ v: Double, _ text: String, _ c: Color) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(.white.opacity(0.08), lineWidth: 9)
                Circle().trim(from: 0, to: max(0.001, min(v, 1)))
                    .stroke(c, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(text).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    .minimumScaleFactor(0.7).padding(.horizontal, 8)
            }
            .frame(width: 92, height: 92)
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetCard()
    }

    func uptime(_ t: TimeInterval) -> String {
        let d = Int(t) / 86_400, h = (Int(t) % 86_400) / 3600, m = (Int(t) % 3600) / 60
        return d > 0 ? "\(d)d \(h)h" : "\(h)h \(m)m"
    }
}

// MARK: - Notificações

struct NotificationsModule: View {
    @ObservedObject var log = NotificationLog.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ModuleTitle(module: .notifications, trailing: log.items.isEmpty ? nil : AnyView(
                Button(L("Limpar")) { log.clear() }.buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))))
            if log.items.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "bell.slash").font(.system(size: 26)).foregroundStyle(.white.opacity(0.4))
                    Text(L("Sem notificações. Agentes, timer e Bandeja aparecem aqui."))
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(log.items) { n in
                            HStack(alignment: .top, spacing: 8) {
                                noteIcon(n).frame(width: 22, height: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(n.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                    Text(n.subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
                                    Spacer(minLength: 0)
                                    Text(n.date.formatted(.relative(presentation: .named)))
                                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                                }
                            }
                            .padding(10).frame(width: 200, height: 92, alignment: .topLeading).widgetCard()
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                }
                .scrollIndicators(.never)
                Spacer(minLength: 0)
            }
        }
        .padding(12).widgetCard(glow: true)
    }

    @ViewBuilder func noteIcon(_ n: NotchNote) -> some View {
        if n.icon.hasPrefix("agent:"), let k = AgentKind(rawValue: String(n.icon.dropFirst(6))) {
            AgentLogo(kind: k, size: 20)
        } else {
            Image(systemName: n.icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(hex: n.colorHex))
        }
    }
}

// MARK: - Relógio (timer + cronômetro)

struct TimerModule: View {
    var body: some View {
        // ocupa o notch aberto inteiro
        TimerWidget(wide: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetCard(glow: true)
    }
}

// MARK: - Downloads

struct DownloadsModule: View {
    @ObservedObject var store = DownloadsStore.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ModuleTitle(module: .downloads, trailing: AnyView(
                Button(L("Abrir pasta")) { NSWorkspace.shared.open(store.folder) }.buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))))
            if store.files.isEmpty {
                Spacer()
                Text(L("Nenhum download recente")).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(store.files, id: \.self) { url in FileTile(url: url) }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .padding(12).widgetCard(glow: true)
        .onAppear { store.acquire() }
        .onDisappear { store.release() }
    }
}

// MARK: - Agentes de IA

struct AgentsModule: View {
    @ObservedObject var agents = AgentMonitor.shared
    @ObservedObject var prefs = Prefs.shared
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                ModuleTitle(module: .agents)
                if agents.running.isEmpty { empty(L("Nenhum agente trabalhando agora")) }
                else { ScrollView { VStack(spacing: 6) { ForEach(agents.running) { AgentRow(session: $0) } } }.scrollIndicators(.never) }
                Spacer(minLength: 0)
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).widgetCard(glow: true)

            VStack(alignment: .leading, spacing: 6) {
                Text(L("Terminaram")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                if agents.recent.isEmpty { empty(L("Quando um agente terminar, responda a ele por aqui")) }
                else { ScrollView { VStack(spacing: 5) { ForEach(agents.recent, id: \.session?.id) { f in if let s = f.session { AgentRow(session: s, finish: f) } } } }.scrollIndicators(.never) }
                Spacer(minLength: 0)
                if !prefs.agentReply {
                    Button { SettingsWindow.shared.show(.agents) } label: { Label(L("Ativar respostas pelo notch"), systemImage: "arrowshape.turn.up.left.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.nfBlue) }.buttonStyle(.plain)
                }
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).widgetCard(glow: true)
        }
    }
    private func empty(_ t: String) -> some View {
        Text(t).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5)).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Observar (espelho grande)

struct ObserveModule: View {
    @ObservedObject var cam = CameraController.shared
    var body: some View {
        HStack(spacing: 20) {
            Spacer()
            Button { Haptics.tap(); cam.toggle() } label: {
                ZStack {
                    if cam.running {
                        CameraPreview(session: cam.session).clipShape(Circle())
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "eye").font(.system(size: 34))
                            Text(L("Toque para se ver")).font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(width: 190, height: 190)
                .bubble(Circle(), glow: true)
                .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle(scale: 0.95))
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Observar")).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                Text(cam.denied ? L("Permita a câmera em Ajustes do Sistema › Privacidade.")
                                : L("Confira o cabelo antes da chamada. A câmera desliga ao fechar o notch."))
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).frame(width: 240, alignment: .leading)
            }
            Spacer()
        }
        .widgetCard(glow: true)
    }
}
