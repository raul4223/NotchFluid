import SwiftUI
import AppKit
import EventKit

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

private struct ModuleTitle: View {
    let module: NotchModule
    var trailing: AnyView? = nil
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: module.icon).foregroundStyle(module.color)
            Text(module.title).foregroundStyle(.white)
            Spacer()
            if let trailing { trailing }
        }
        .font(.system(size: 12, weight: .semibold))
    }
}

// MARK: - Mídia

struct MediaModule: View {
    @ObservedObject var p = NowPlayingService.shared
    @ObservedObject var lyrics = LyricsService.shared
    @LState private var showLyrics = UserDefaults.standard.bool(forKey: "showLyrics")

    private var lyricsOn: Bool { showLyrics && lyrics.available }

    var body: some View {
        HStack(spacing: 18) {
            if !lyricsOn { Spacer(minLength: 0) }          // sem letra: player centralizado
            artwork(size: lyricsOn ? 120 : 150)
            info.frame(width: lyricsOn ? 210 : 300, alignment: .leading)
            if lyricsOn {
                LyricsPanel()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .widgetCard(glow: true)
        .animation(Anim.tab, value: lyricsOn)
    }

    func artwork(size: CGFloat) -> some View {
        Group {
            if let art = p.artwork { Image(nsImage: art).resizable().scaledToFill() }
            else if let ic = p.sourceIcon { Image(nsImage: ic).resizable().scaledToFit().padding(20) }
            else { Image(systemName: "music.note").font(.system(size: 40)).foregroundStyle(.white.opacity(0.5)) }
        }
        .frame(width: p.isVideo ? size * 1.5 : size, height: size)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: p.artworkColor.opacity(0.45), radius: 18)
    }

    var info: some View {
        VStack(alignment: .leading, spacing: 8) {
            Marquee(text: p.hasTrack ? p.title : "Nada tocando", size: 17, weight: .bold, color: .white)
            Marquee(text: p.artist, size: 13, weight: .regular, color: .white.withAlphaComponent(0.6))
            if let ic = p.sourceIcon {
                HStack(spacing: 5) {
                    Image(nsImage: ic).resizable().frame(width: 14, height: 14)
                    Text(p.isVideo ? "Vídeo" : "Música").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 12) {
                GlassCircleButton(systemName: "backward.fill", size: 36) { p.send("previous") }
                GlassCircleButton(systemName: p.isPlaying ? "pause.fill" : "play.fill", size: 46,
                                  tint: p.artworkColor.opacity(0.6)) { p.send("toggle") }
                GlassCircleButton(systemName: "forward.fill", size: 36) { p.send("next") }
                if lyrics.available {
                    // botão Letra: só aparece quando a música tem letra
                    GlassCircleButton(systemName: "quote.bubble.fill", size: 36,
                                      tint: showLyrics ? Color.nfBlue.opacity(0.7) : nil) {
                        showLyrics.toggle()
                        UserDefaults.standard.set(showLyrics, forKey: "showLyrics")
                    }
                    .help(showLyrics ? "Esconder letra" : "Mostrar letra")
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .frame(height: 150)
    }
}

/// Letra: sincronizada (linha atual em destaque, rola sozinha) ou simples (rolável).
struct LyricsPanel: View {
    @ObservedObject var lyrics = LyricsService.shared
    @ObservedObject var p = NowPlayingService.shared

    var body: some View {
        if lyrics.synced {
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
                    .font(.system(size: on ? 17 : 13, weight: on ? .bold : .medium))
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
            gauge("Memória", s.memory, String(format: "%.1f GB", s.memoryUsedGB), Color(red: 0.75, green: 0.55, blue: 1))
            if let b = s.battery {
                gauge(s.charging ? "Bateria ⚡︎" : "Bateria", b, String(format: "%.0f%%", b * 100),
                      b < 0.2 ? .red : Color(red: 0.35, green: 0.9, blue: 0.5))
            }
            gauge("Disco livre", s.diskFree, String(format: "%.0f GB", s.diskFreeGB), Color(red: 1, green: 0.75, blue: 0.3))
            VStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath").font(.system(size: 22)).foregroundStyle(.white.opacity(0.8))
                Text(uptime(s.uptime)).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text("Ligado há").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).widgetCard()
        }
        .onAppear { s.start() }
        .onDisappear { s.stop() }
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

// MARK: - Calendário

struct CalendarModule: View {
    @ObservedObject var cal = CalendarService.shared
    @LState private var events: [EKEvent] = []

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 2) {
                Text(Date.now.formatted(.dateTime.weekday(.wide)).capitalized)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(NotchModule.calendar.color)
                Text(Date.now.formatted(.dateTime.day()))
                    .font(.system(size: 54, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text(Date.now.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
            }
            .frame(width: 170).frame(maxHeight: .infinity).widgetCard(glow: true)

            VStack(alignment: .leading, spacing: 6) {
                ModuleTitle(module: .calendar)
                if !cal.authorized {
                    Spacer()
                    Text("Permita o acesso ao Calendário em Ajustes do Sistema › Privacidade.")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                } else if events.isEmpty {
                    Spacer()
                    Text("Nenhum evento no resto do dia 🎉").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                        .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(events, id: \.eventIdentifier) { e in
                                HStack(spacing: 8) {
                                    Capsule().fill(Color(cgColor: e.calendar.cgColor)).frame(width: 4, height: 26)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(e.title ?? "Sem título").font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.white).lineLimit(1)
                                        Text(e.isAllDay ? "Dia inteiro" :
                                                "\(e.startDate.formatted(date: .omitted, time: .shortened)) – \(e.endDate.formatted(date: .omitted, time: .shortened))")
                                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                                    }
                                    Spacer()
                                }
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).widgetCard()
        }
        .onAppear { cal.requestIfNeeded(); events = cal.todayEvents() }
        .onChange(of: cal.authorized) { _, _ in events = cal.todayEvents() }
    }
}

// MARK: - Notificações

struct NotificationsModule: View {
    @ObservedObject var log = NotificationLog.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ModuleTitle(module: .notifications, trailing: log.items.isEmpty ? nil : AnyView(
                Button("Limpar") { log.clear() }.buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))))
            if log.items.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "bell.slash").font(.system(size: 26)).foregroundStyle(.white.opacity(0.4))
                    Text("Sem notificações. Agentes, timer e Bandeja aparecem aqui.")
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
                Button("Abrir pasta") { NSWorkspace.shared.open(store.folder) }.buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))))
            if store.files.isEmpty {
                Spacer()
                Text("Nenhum download recente").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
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
        .onAppear { store.start() }
        .onDisappear { store.stop() }
    }
}

/// Ícone de arquivo: arrastar para fora, duplo clique abre, menu de contexto.
struct FileTile: View {
    let url: URL
    @LState private var hovering = false
    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 54, height: 54)
            Text(url.lastPathComponent).font(.system(size: 10)).foregroundStyle(.white.opacity(0.8))
                .lineLimit(2).multilineTextAlignment(.center).frame(width: 78)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(hovering ? 0.08 : 0)))
        .scaleEffect(hovering ? 1.05 : 1)
        .animation(Anim.peek, value: hovering)
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Abrir") { NSWorkspace.shared.open(url) }
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Enviar por AirDrop") { airDrop([url]) }
        }
        .help(url.lastPathComponent)
    }
}

// MARK: - Agentes de IA

struct AgentsModule: View {
    @ObservedObject var agents = AgentMonitor.shared
    @ObservedObject var log = NotificationLog.shared
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                ModuleTitle(module: .agents)
                if agents.running.isEmpty {
                    Spacer()
                    Text("Nenhum agente trabalhando agora").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                        .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ForEach(agents.running) { s in
                        HStack(spacing: 10) {
                            AgentLogo(kind: s.kind, size: 22)
                            Text(s.kind.displayName).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            Spacer()
                            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                                Text(clock(ctx.date.timeIntervalSince(s.startedAt)))
                                    .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(s.kind.color)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(s.kind.color.opacity(0.12)))
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).widgetCard(glow: true)

            VStack(alignment: .leading, spacing: 6) {
                Text("Terminaram").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                let done = log.items.filter { $0.icon.hasPrefix("agent:") }.prefix(5)
                if done.isEmpty {
                    Spacer()
                    Text("—").foregroundStyle(.white.opacity(0.3)).frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ForEach(Array(done)) { n in
                        HStack(spacing: 8) {
                            if let k = AgentKind(rawValue: String(n.icon.dropFirst(6))) { AgentLogo(kind: k, size: 16) }
                            Text(n.subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                            Spacer()
                            Text(n.date.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(12).frame(width: 290).frame(maxHeight: .infinity).widgetCard()
        }
    }

    func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t)), h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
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
                            Text("Toque para se ver").font(.system(size: 12, weight: .semibold))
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
                Text("Observar").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                Text(cam.denied ? "Permita a câmera em Ajustes do Sistema › Privacidade."
                                : "Confira o cabelo antes da chamada. A câmera desliga ao fechar o notch.")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).frame(width: 240, alignment: .leading)
            }
            Spacer()
        }
        .widgetCard(glow: true)
    }
}
