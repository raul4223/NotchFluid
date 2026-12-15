import SwiftUI
import EventKit

/// Recanto: widgets escolhidos pelo usuário (Prefs.homeWidgets), na ordem dele.
/// O lápis no canto (aparece ao passar o mouse) entra no modo de edição: tirar, reordenar e adicionar.
struct HomeView: View {
    @ObservedObject var prefs = Prefs.shared
    @EnvironmentObject var vm: NotchViewModel
    @LState private var editing = false
    @LState private var hovering = false

    var body: some View {
        let ws = prefs.homeWidgets
        Group {
            if editing { HomeEditor(done: { withAnimation(Anim.tab) { editing = false } }) }
            else if ws.isEmpty { emptyState }
            else { widgets(ws) }
        }
        .transition(.blurReplace)
        .animation(Anim.tab, value: editing)
        .animation(Anim.tab, value: prefs.homeWidgetIDs)
        .overlay(alignment: .bottomTrailing) {
            if !editing && !ws.isEmpty {
                GlassCircleButton(systemName: "pencil", size: 24) { startEditing() }
                    .help("Editar o Recanto")
                    .opacity(hovering ? 1 : 0)
                    .offset(x: 8, y: 8)
                    .animation(Anim.peek, value: hovering)
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Editar o Recanto…") { startEditing() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .nfEditHome)) { _ in startEditing() }
    }

    private func startEditing() {
        Haptics.tap()
        withAnimation(Anim.tab) { editing = true }
    }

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
        }
    }

    private var emptyState: some View {
        Button { startEditing() } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").font(.system(size: 28))
                Text("Escolha o que mostrar no Recanto").font(.system(size: 13, weight: .semibold))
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
    /// Pede ao Recanto aberto para entrar no modo de edição (usado pelos Ajustes).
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
        }
    }
}

// MARK: - Edição

/// Modo de edição: os cartões viram miniaturas com ✕ e setas; embaixo, os widgets que ainda cabem.
private struct HomeEditor: View {
    @ObservedObject var prefs = Prefs.shared
    let done: () -> Void

    var body: some View {
        let ws = prefs.homeWidgets
        VStack(spacing: 10) {
            GeometryReader { geo in
                let widths = HomeLayout.widths(ws, in: geo.size.width)
                HStack(spacing: HomeLayout.spacing) {
                    if ws.isEmpty {
                        Text("Nenhum widget. Adicione abaixo.")
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .widgetCard()
                    }
                    ForEach(Array(ws.enumerated()), id: \.element) { i, w in
                        tile(w, index: i, count: ws.count).frame(width: widths[i])
                    }
                }
            }
            HStack(spacing: 6) {
                Text("Adicionar").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                ForEach(HomeWidget.allCases.filter { !ws.contains($0) }) { w in
                    let fits = HomeLayout.fits(ws + [w])
                    GlassCapsuleButton {
                        Haptics.tap()
                        prefs.homeWidgets = ws + [w]
                    } label: {
                        Label(w.title, systemImage: w.icon)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(fits ? 0.9 : 0.35))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                    }
                    .disabled(!fits)
                    .help(fits ? "Adicionar \(w.title)" : "Sem espaço: tire outro widget primeiro")
                }
                Spacer(minLength: 0)
                Button("Padrão") { Haptics.tap(); prefs.homeWidgets = HomeWidget.defaults }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                GlassCapsuleButton(tint: Color.nfBlue.opacity(0.6), action: done) {
                    Text("Concluir").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 5)
                }
            }
            .frame(height: 28)
        }
    }

    private func tile(_ w: HomeWidget, index i: Int, count: Int) -> some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            Image(systemName: w.icon).font(.system(size: 26, weight: .medium)).foregroundStyle(w.color)
            Text(w.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                GlassCircleButton(systemName: "chevron.left", size: 24) { move(i, by: -1) }
                    .disabled(i == 0).opacity(i == 0 ? 0.3 : 1)
                GlassCircleButton(systemName: "chevron.right", size: 24) { move(i, by: 1) }
                    .disabled(i == count - 1).opacity(i == count - 1 ? 0.3 : 1)
            }
        }
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetCard()
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                .foregroundStyle(.white.opacity(0.25))
        }
        .overlay(alignment: .topTrailing) {
            Button {
                Haptics.tap()
                prefs.homeWidgets.removeAll { $0 == w }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 17)).symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color(red: 1, green: 0.3, blue: 0.3).opacity(0.85))
                    .padding(7)
            }
            .buttonStyle(PressScaleStyle())
            .help("Tirar \(w.title) do Recanto")
        }
    }

    private func move(_ i: Int, by d: Int) {
        var ws = prefs.homeWidgets
        let j = i + d
        guard ws.indices.contains(j) else { return }
        Haptics.tap()
        ws.swapAt(i, j)
        prefs.homeWidgets = ws
    }
}

// MARK: - Cartões compactos

private struct CardTitle: View {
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
                .help("Abrir Mídia")
                VStack(alignment: .leading, spacing: 4) {
                    Marquee(text: p.hasTrack ? p.title : "Nada tocando", size: 14, weight: .bold, color: .white)
                    Marquee(text: p.artist, size: 11, weight: .regular, color: .white.withAlphaComponent(0.6))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Spacer(minLength: 0)
                GlassCircleButton(systemName: "backward.fill", size: 34) { p.send("previous") }
                GlassCircleButton(systemName: p.isPlaying ? "pause.fill" : "play.fill", size: 44,
                                  tint: p.artworkColor.opacity(0.6)) { p.send("toggle") }
                GlassCircleButton(systemName: "forward.fill", size: 34) { p.send("next") }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
    }
}

/// Agentes: quem está trabalhando agora (com o tempo) ou os últimos que terminaram.
struct HomeAgentsCard: View {
    @ObservedObject var agents = AgentMonitor.shared
    @ObservedObject var log = NotificationLog.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            CardTitle(widget: .agents, trailing: agents.running.isEmpty ? nil : "\(agents.running.count) ativo\(agents.running.count > 1 ? "s" : "")")
            if !agents.running.isEmpty {
                ForEach(agents.running.prefix(3)) { s in
                    HStack(spacing: 8) {
                        AgentLogo(kind: s.kind, size: 18)
                        Text(s.kind.displayName).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(clock(ctx.date.timeIntervalSince(s.startedAt)))
                                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(s.kind.color)
                        }
                    }
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(s.kind.color.opacity(0.12)))
                }
            }
            let done = log.items.filter { $0.icon.hasPrefix("agent:") }.prefix(agents.running.isEmpty ? 4 : max(0, 3 - agents.running.count))
            if agents.running.isEmpty && done.isEmpty {
                Spacer(minLength: 0)
                Text("Nenhum agente trabalhando agora")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            } else if !done.isEmpty {
                if agents.running.isEmpty {
                    Text("Terminaram").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.45))
                }
                ForEach(Array(done)) { n in
                    HStack(spacing: 7) {
                        if let k = AgentKind(rawValue: String(n.icon.dropFirst(6))) { AgentLogo(kind: k, size: 14) }
                        Text(n.subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(n.date.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t)), h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

/// Calendário: data de hoje e os próximos eventos do dia.
struct HomeCalendarCard: View {
    @ObservedObject var cal = CalendarService.shared
    @LState private var events: [EKEvent] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Date.now.formatted(.dateTime.day()))
                    .font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 0) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide)).capitalized)
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(HomeWidget.calendar.color)
                    Text(Date.now.formatted(.dateTime.month(.wide)))
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer(minLength: 0)
            }
            if !cal.authorized {
                Spacer(minLength: 0)
                Text("Permita o Calendário em Ajustes do Sistema › Privacidade.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            } else if events.isEmpty {
                Spacer(minLength: 0)
                Text("Nada no resto do dia 🎉").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity)
            } else {
                ForEach(events.prefix(3), id: \.eventIdentifier) { e in
                    HStack(spacing: 7) {
                        Capsule().fill(Color(cgColor: e.calendar.cgColor)).frame(width: 3, height: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.title ?? "Sem título").font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white).lineLimit(1)
                            Text(e.isAllDay ? "Dia inteiro" :
                                    "\(e.startDate.formatted(date: .omitted, time: .shortened)) – \(e.endDate.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                        }
                        Spacer(minLength: 0)
                    }
                }
                if events.count > 3 {
                    Text("+\(events.count - 3) mais").font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .onAppear { cal.requestIfNeeded(); events = cal.todayEvents() }
        .onChange(of: cal.authorized) { _, _ in events = cal.todayEvents() }
    }
}
