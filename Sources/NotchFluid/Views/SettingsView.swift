import SwiftUI
import AppKit
import ServiceManagement

final class SettingsWindow {
    static let shared = SettingsWindow()
    weak var vm: NotchViewModel?
    private var window: NSWindow?

    func show(_ section: SettingsSection? = nil) {
        if let section, let w = window { w.contentView = NSHostingView(rootView: SettingsView(vm: vm, section: section)) }
        if window == nil {
            let w = SettingsNSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 660),
                                     styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = L("Ajustes do NotchFluid")
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
            // barra vazia: o macOS afasta os botões da janela do canto, que aqui é bem redondo
            w.toolbar = NSToolbar(); w.toolbarStyle = .unified; w.titlebarSeparatorStyle = .none
            w.appearance = NSAppearance(named: .darkAqua)
            w.isOpaque = false; w.backgroundColor = .clear
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(vm: vm, section: section ?? .look))
            w.minSize = NSSize(width: 720, height: 460)
            window = w
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                ColorPick.shared.close()
                // fim da pré-visualização: solta o notch
                if let vm = self?.vm, vm.previewPinned { vm.previewPinned = false; vm.isPinned = false; vm.close() }
            }
        }
        // Abre ABAIXO do notch aberto (antes abria centralizada e a barra de título ficava atrás do notch)
        if let w = window {
            let screen = NotchGeometry.current().screen.visibleFrame
            let top = NotchGeometry.current().screen.frame.maxY - NotchMetrics.openSize.height - 24
            var f = w.frame
            f.size.height = min(f.height, top - screen.minY - 12)
            f.origin.x = screen.midX - f.width / 2
            f.origin.y = top - f.height
            w.setFrame(f, display: false)
        }
        // o notch fecha ao abrir os Ajustes (a pré-visualização reabre e fixa quando pedida)
        if let vm, !vm.previewPinned { vm.isPinned = false; vm.hotkeyHold = false; vm.close() }
        if CommandLine.arguments.contains("--behind"), let w = window {      // capturas: não rouba o foco e diz o número da janela
            w.orderBack(nil); print("settings-window \(w.windowNumber)"); fflush(stdout); return
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Fecha com Esc ou ⌘W (o app não tem menu, então o atalho padrão não existe).
final class SettingsNSWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(nil) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "w" { performClose(nil); return true }
        return super.performKeyEquivalent(with: e)
    }
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case look, home, music, calendar, alerts, lock, agents, general, privacy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .look: L("Aparência"); case .home: L("Recanto"); case .music: L("Música"); case .calendar: L("Calendário"); case .alerts: L("Avisos")
        case .lock: L("Tela bloqueada"); case .agents: L("Agentes"); case .general: L("Geral"); case .privacy: L("Privacidade")
        }
    }
    var glyph: Glyph {
        switch self {
        case .look: .look; case .home: .home; case .music: .music; case .calendar: .calendar; case .alerts: .alerts
        case .lock: .lock; case .agents: .agents; case .general: .general; case .privacy: .privacy
        }
    }
}

struct SettingsView: View {
    var vm: NotchViewModel?
    @LState var section: SettingsSection
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var cal = CalendarModel.shared
    @ObservedObject private var calService = CalendarService.shared
    @AppStorage("openOnHover") private var openOnHover = true
    @AppStorage("hoverDelay") private var hoverDelay = 0.18
    @AppStorage("haptics") private var haptics = true
    @AppStorage("liveActivities") private var liveActivities = false
    @LState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @LState private var loginError: String?
    @ObservedObject private var bridge = AgentBridge.shared
    @LState private var axGranted = Accessibility.granted

    @Namespace private var ns
    @LState private var replay = 0

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                // faixa da barra de título: arrasta a janela, nada clicável aqui
                Text(section.title).font(.system(size: 20, weight: .bold)).frame(height: 52).padding(.leading, 14).accessibilityAddTraits(.isHeader)
                if section == .look { NotchPreview(replay: replay).padding(.bottom, 14) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) { page }.padding(.bottom, 22)
                }
                .scrollIndicators(.automatic).id(section)
                // sem isto o macOS estende a rolagem por baixo da barra de título e o texto cobre o nome da seção
                .clipped()
            }
            .padding(.horizontal, 20)
        }
        .font(.system(size: 13)).foregroundStyle(.white)
        .toggleStyle(SettingsSwitchStyle()).buttonStyle(SettingsButtonStyle())
        .frame(minWidth: 720, maxWidth: .infinity, minHeight: 460, maxHeight: .infinity)
        .background(SettingsBackdrop())
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in axGranted = Accessibility.granted }
        .onAppear { calService.refresh(); cal.load() }
    }

    private var sidebar: some View {
        VStack(spacing: 3) {
            ForEach(SettingsSection.allCases) { s in
                let on = section == s
                Button { Haptics.tap(); withAnimation(Anim.tab) { section = s } } label: {
                    HStack(spacing: 11) {
                        GlyphIcon(s.glyph).foregroundStyle(on ? Bubble.rim : .white).compositingGroup().opacity(on ? 1 : 0.7)
                        Text(s.title).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundStyle(.white.opacity(on ? 1 : 0.78)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).frame(height: 36)
                    .background { if on { Capsule().fill(.white.opacity(0.13)).overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 0.8)).matchedGeometryEffect(id: "sel", in: ns) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 8)
            Text("NotchFluid \(Updater.currentVersion)").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
        }
        .padding(.top, 56).padding([.horizontal, .bottom], 12).frame(width: 190)
        .background(.black.opacity(0.22)).clipShape(UnevenRoundedRectangle(topLeadingRadius: SettingsBackdrop.radius, bottomLeadingRadius: SettingsBackdrop.radius, style: .continuous))
    }

    @ViewBuilder private var page: some View {
        switch section {
        case .look: look
        case .home: home
        case .music: music
        case .calendar: calendar
        case .alerts: alerts
        case .lock: lock
        case .agents: agents
        case .general: general
        case .privacy: privacy
        }
    }

    private func note(_ t: String) -> some View { Text(t).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.62)).fixedSize(horizontal: false, vertical: true).containerValue(\.attached, true) }
    private func preview() {
        guard let vm else { return }
        vm.previewPinned = true; vm.isPinned = true; vm.open(.home)
    }

    // MARK: Aparência
    @ViewBuilder private var look: some View {
        SettingsCard(L("Vidro")) {
            HStack(spacing: 12) {
                ForEach(GlassStyle.allCases) { s in
                    Button { prefs.glassStyle = s } label: {
                        VStack(spacing: 6) {
                            GlassSample(style: s, wall: NotchPreview.wall).frame(height: 64)
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(prefs.glassStyle == s ? Bubble.rim : .clear, lineWidth: 2.5))
                            Text(s.title).font(.system(size: 12, weight: prefs.glassStyle == s ? .semibold : .regular)).foregroundStyle(.white.opacity(prefs.glassStyle == s ? 1 : 0.7))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(prefs.glassStyle == s ? .isSelected : [])
                }
            }
            if prefs.glassStyle == .dynamic {
                slider(L("Altura do preto"), $prefs.glassDepth, L("Só no topo"), L("Quase tudo"))
                slider(L("Suavidade do degradê"), $prefs.glassSoftness, L("Curta"), L("Longa"))
                note(L("O preto sai do notch e se dissolve em vidro até a base."))
            }
            slider(L("Transparência"), $prefs.transparency, L("Sólido"), L("Transparente"))
        }
        SettingsCard(L("Cor")) {
            HStack(spacing: 10) {
                ForEach(NotchPalette.presets) { p in PaletteSwatch(palette: p, selected: prefs.paletteID == p.id, ring: .white) { prefs.paletteID = p.id } }
                PaletteSwatch(palette: .custom(NSColor(hex: prefs.customColorHex) ?? .systemBlue), selected: prefs.paletteID == "custom", ring: .white) { prefs.paletteID = "custom" }
                Button { ColorPick.shared.open() } label: {
                    GlyphIcon(.plus, size: 14).frame(width: 26, height: 26).background(Circle().fill(.white.opacity(0.12))).contentShape(Circle())
                }
                .buttonStyle(.plain).help(L("Escolher uma cor personalizada")).accessibilityLabel(L("Escolher uma cor personalizada"))
                Spacer()
                Text(prefs.palette.name).foregroundStyle(.secondary)
            }
        }
        SettingsCard(L("Forma e movimento")) {
            slider(L("Cantos"), $prefs.roundness, L("Retos"), L("Bolha"), 0.5...1.6)
            slider(L("Fluidez"), $prefs.fluidity, L("Firme"), L("Gelatinosa"), replays: true)
        }
        SettingsCard {
            HStack { Button(L("Restaurar padrão")) { prefs.resetAppearance() }; Spacer(); Button(L("Ver no notch"), action: preview) }
        }
    }
    private func slider(_ t: String, _ v: Binding<Double>, _ a: String, _ b: String, _ r: ClosedRange<Double> = 0...1, replays: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(t).lineLimit(1).minimumScaleFactor(0.85).frame(width: 138, alignment: .leading)
            Text(a).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.62)).frame(width: 66, alignment: .trailing)
            SettingsSlider(title: t, value: v, range: r) { if replays { replay += 1 } }
            Text(b).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.62)).frame(width: 74, alignment: .leading)
        }
    }

    // MARK: Recanto
    @ViewBuilder private var home: some View {
        SettingsCard("Widgets") {
            ForEach(prefs.homeWidgets) { w in HStack(spacing: 11) { GlyphIcon(w.glyph).foregroundStyle(Bubble.rim); Text(w.title) } }
            if prefs.homeWidgets.isEmpty { Text(L("Nenhum widget escolhido")).foregroundStyle(.secondary) }
            HStack { note(L("Na galeria você arrasta, redimensiona e vê a prévia de cada um.")); Spacer(); Button(L("Abrir a galeria…")) { GalleryWindow.shared.show() }.buttonStyle(SettingsButtonStyle(prominent: true)) }
        }
        SettingsCard(L("Relógio")) {
            Toggle(L("Inverter a rolagem no timer"), isOn: $prefs.timerScrollInverted)
            note(prefs.timerScrollInverted ? L("Rolar para baixo sobre as horas, os minutos ou os segundos aumenta o tempo.") : L("Rolar para cima sobre as horas, os minutos ou os segundos aumenta o tempo."))
        }
    }

    // MARK: Música
    @ViewBuilder private var music: some View {
        SettingsCard {
            Toggle(L("Mostrar o que está tocando no notch"), isOn: $prefs.showMedia)
            Toggle(L("Buscar letras na internet"), isOn: $prefs.onlineLyrics)
            Toggle(L("Buscar músicas e álbuns do artista"), isOn: $prefs.onlineArtist)
            Toggle(L("Mostrar a lista de reprodução do player"), isOn: $prefs.onlineQueue)
            note(L("As letras vêm da LRCLIB e recebem só título, artista, álbum e duração. O artista vem da página pública dele no Spotify ou da busca do iTunes, que recebe só o nome. A lista vem da página pública dela no Spotify ou no YouTube, sem login."))
        }
        FollowSection()
        SpotifySection()
        SettingsCard(L("Tela cheia")) {
            HStack { Text(L("Abrir com ⌥⌘P ou clicando na capa")); Spacer(); Button(L("Abrir agora")) { FullscreenPlayer.shared.show() } }
            Toggle(L("Capas animadas do Apple Music"), isOn: $prefs.motionCover)
            note(L("Servem para qualquer player, quando o álbum tem uma. Envia à Apple só a música e o álbum."))
            note(L("Espaço pausa, as setas trocam de música e mudam o volume, Esc sai."))
        }
    }

    // MARK: Calendário
    @ViewBuilder private var calendar: some View {
        SettingsCard {
            HStack { Text(L("Visualização")); Spacer(); SettingsSegmented(items: CalendarStyle.allCases.map { ($0, $0.title) }, selection: $prefs.calStyle) }
            Toggle(L("Mostrar o número da semana"), isOn: $prefs.calWeekNumber)
            Toggle(L("Mostrar lembretes"), isOn: Binding(get: { prefs.calReminders }, set: { on in
                if on { cal.requestReminders { ok in prefs.calReminders = ok } } else { prefs.calReminders = false }
            }))
        }
        SettingsCard(L("Calendários")) {
            if !calService.authorized {
                HStack { Text(L("Sem acesso ao Calendário")).foregroundStyle(.secondary); Spacer(); Button(L("Permitir…")) {
                    calService.requestIfNeeded(force: true)
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) } }
            }
            ForEach(cal.calendars, id: \.id) { c in
                Toggle(isOn: Binding(get: { !prefs.calHidden.contains(c.id) }, set: { on in
                    if on { prefs.calHidden.removeAll { $0 == c.id } } else { prefs.calHidden.append(c.id) }
                })) { Label { Text(c.title) } icon: { Circle().fill(c.color).frame(width: 10, height: 10) } }
            }
        }
    }

    // MARK: Avisos
    @ViewBuilder private var alerts: some View {
        SettingsCard(L("Volume e brilho")) {
            Toggle(L("Mostrar o volume no notch"), isOn: $prefs.alertVolume)
            Toggle(L("Mostrar o brilho no notch"), isOn: $prefs.alertBrightness)
            Toggle(L("Barra em segmentos"), isOn: $prefs.segmentedLevel)
            Toggle(L("Esconder o indicador do macOS"), isOn: ax($prefs.replaceSystemHUD))
            if prefs.replaceSystemHUD && !axGranted { axRow } else { note(L("O NotchFluid assume só as teclas de volume e brilho. O que você digita não passa por ele.")) }
        }
        SettingsCard(L("Sistema")) {
            Toggle(L("Bateria do Mac e dos acessórios"), isOn: $prefs.alertBattery)
            Toggle(L("Downloads concluídos"), isOn: $prefs.alertDownloads)
        }
        SettingsCard(L("Mensagens (beta)")) {
            Toggle(L("Ver e responder mensagens pelo notch"), isOn: ax($prefs.alertMessages))
            if prefs.alertMessages && !axGranted { axRow }
            note(L("Funciona com Mensagens, WhatsApp, Telegram, Signal, Slack e Discord. Lê o aviso que o macOS mostra no canto da tela, então as notificações do app precisam estar ligadas em formato de faixa ou alerta. Nada é guardado. Se o app não aceitar a resposta pelo aviso, o texto é copiado e a conversa se abre."))
        }
    }
    private var axRow: some View {
        HStack { HStack(spacing: 8) { GlyphIcon(.warning, size: 16); Text(L("Falta permitir a Acessibilidade")) }.foregroundStyle(.orange); Spacer(); Button(L("Permitir…")) { Accessibility.openPane() } }
    }
    private func ax(_ b: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { b.wrappedValue }, set: { b.wrappedValue = $0; if $0 && !Accessibility.granted { Accessibility.request() } })
    }

    // MARK: Tela bloqueada
    @ViewBuilder private var lock: some View {
        SettingsCard {
            Toggle(L("Mostrar na tela bloqueada"), isOn: $prefs.lockScreen)
            Toggle(L("Música tocando"), isOn: $prefs.lockMusic).disabled(!prefs.lockScreen)
            Toggle(L("Timer, cronômetro e ficar acordado"), isOn: $prefs.lockTimers).disabled(!prefs.lockScreen)
            HStack { note(L("Qualquer pessoa na frente do Mac vê estes cartões.")); Spacer()
                Button(L("Ver prévia")) { LockScreen.shared.show(locked: false); DispatchQueue.main.asyncAfter(deadline: .now() + 5) { LockScreen.shared.hide() } } }
        }
    }

    // MARK: Agentes
    @ViewBuilder private var agents: some View {
        SettingsCard {
            Toggle(L("Mostrar agentes no notch"), isOn: $prefs.showAgents)
            Toggle(L("Som ao terminar ou perguntar"), isOn: $prefs.agentSound)
        }
        SettingsCard(L("Responder pelo notch")) {
            Toggle(L("Responder e escolher opções"), isOn: $prefs.agentReply)
            note(L("Passe o mouse numa sessão e clique em Responder. Quando o Claude fizer uma pergunta, as opções aparecem no notch."))
            Toggle(L("Mostrar a pergunta mesmo com o app do agente aberto"), isOn: $prefs.agentAskAlways).disabled(!prefs.agentReply && !prefs.agentApprove)
            note(L("Desligado, a pergunta só vem ao notch quando você está em outro app. Ligado, ela vem sempre ao notch, e “Ver no app” a devolve."))
            Toggle(L("Permitir ou negar comandos"), isOn: $prefs.agentApprove)
            note(L("Claude e Codex. No Codex, abra o terminal, digite /hooks e confirme o NotchFluid uma vez."))
            if let e = bridge.lastError { HStack(spacing: 8) { GlyphIcon(.warning, size: 16); Text(e).font(.caption) }.foregroundStyle(.orange) }
            note(L("Ao ligar, o app acrescenta uma entrada na configuração do Claude Code (e do Codex, para permissões) e guarda uma cópia do arquivo. Ao desligar, retira. Tudo acontece dentro do Mac."))
        }
        SettingsCard(L("Agentes")) {
            ForEach(AgentKind.allCases) { k in
                HStack(spacing: 8) {
                    AgentLogo(kind: k, size: 18); Text(k.displayName); Spacer()
                    Text(k.isDetected ? L("Detectado") : L("Não encontrado")).font(.caption).foregroundStyle(k.isDetected ? Color.green : Color.secondary)
                }
            }
        }
    }

    // MARK: Geral
    @ViewBuilder private var general: some View {
        SettingsCard(L("Abrir o notch")) {
            Toggle(L("Abrir ao passar o mouse (senão, clique)"), isOn: $openOnHover)
            HStack(spacing: 10) { Text(L("Atraso")).frame(width: 138, alignment: .leading); SettingsSlider(title: L("Atraso"), value: $hoverDelay, range: 0...0.6); Text(String(format: "%.2f s", hoverDelay)).monospacedDigit().frame(width: 48, alignment: .trailing) }.disabled(!openOnHover)
            Toggle(L("Liberar os ícones atrás do notch"), isOn: $prefs.wingsYield)
            note(L("Com música ou agente ativo, passar o mouse nas laterais recolhe o notch para você clicar na barra de menus."))
            Toggle(L("Resposta tátil"), isOn: $haptics)
            Toggle(L("Timer, eventos e ficar acordado no notch fechado"), isOn: $liveActivities)
                .onChange(of: liveActivities) { _, _ in NotificationCenter.default.post(name: .liveActivitiesChanged, object: nil) }
            Toggle(L("Iniciar com o macOS"), isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; loginError = nil }
                    catch { loginError = error.localizedDescription; launchAtLogin = SMAppService.mainApp.status == .enabled }
                }
            if let e = loginError { Text(e).font(.caption).foregroundStyle(.red) }
        }
        SettingsCard(L("Atualizações")) {
            HStack { Text(L("Versão \(Updater.currentVersion)")); Spacer(); Text(updateStatus).font(.caption).foregroundStyle(updateStatusColor) }
            Toggle(L("Verificar automaticamente"), isOn: $updater.autoCheck)
            Toggle(L("Instalar automaticamente (com o notch fechado)"), isOn: $updater.autoInstall).disabled(!updater.autoCheck)
            HStack {
                Button(L("Verificar agora")) { Task { await updater.check(userInitiated: true) } }
                    .disabled(updater.status == .checking || updater.status == .downloading || updater.status == .installing)
                Spacer()
                if case .failed = updater.status { Button(L("Ver registro")) { NSWorkspace.shared.open(Updater.logURL) } }
                if case .available(let v) = updater.status { Button(L("Instalar \(v) e reiniciar")) { Task { await updater.install() } }.buttonStyle(SettingsButtonStyle(prominent: true)) }
            }
            if case .available = updater.status, !updater.releaseNotes.isEmpty { Text(updater.releaseNotes).font(.caption).foregroundStyle(.secondary).lineLimit(6) }
        }
        SettingsCard {
            HStack {
                Button(L("Ver as boas-vindas de novo")) { Settings.onboardingDone = false; vm?.open(.onboarding) }
                Spacer()
                Button(L("Sair do NotchFluid")) { NSApp.terminate(nil) }
            }
        }
    }

    // MARK: Privacidade
    @ViewBuilder private var privacy: some View {
        SettingsCard {
            HStack(alignment: .top, spacing: 13) { GlyphIcon(.privacy, size: 28).foregroundStyle(Bubble.rim); VStack(alignment: .leading, spacing: 3) {
                Text(L("Tudo fica no seu Mac")).font(.headline)
                Text(L("Sem conta, servidor, anúncio ou rastreamento. Notas, arquivos, agenda, mensagens, som e câmera nunca são enviados.")).font(.callout).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
            } }
        }
        SettingsCard(L("O que usa a internet")) {
            Toggle(L("Letras (LRCLIB)"), isOn: $prefs.onlineLyrics); note(L("Envia título, artista, álbum e duração da música."))
            HStack { Text(L("Letra que acompanha a música (beta)")); Spacer(); Text(prefs.lyricFollow ? L("Ligado") : L("Desligado")).foregroundStyle(.secondary) }; note(L("Ouve só o player, no próprio Mac, e não grava nem envia o som. A internet é usada pelo macOS para baixar o idioma, se você pedir."))
            Toggle(L("Artista (Spotify e iTunes)"), isOn: $prefs.onlineArtist); note(L("No Spotify, pede as páginas públicas da faixa e do artista. Nos outros, envia só o nome do artista. Ao tocar pelo YouTube, busca a música lá."))
            Toggle(L("Lista de reprodução (Spotify e YouTube)"), isOn: $prefs.onlineQueue); note(L("Pede a página pública da lista e as capas, sem login nem cookies."))
            HStack { Text("Spotify Connect"); Spacer(); Text(SpotifyConnect.shared.connected ? L("Conectado") : L("Desligado")).foregroundStyle(.secondary) }; note(L("Só se você conectar sua conta em Música: lê os aparelhos e a fila. O acesso fica nas Chaves deste Mac."))
            Toggle(L("Capas animadas (Apple Music)"), isOn: $prefs.motionCover); note(L("Envia título, artista e álbum da música para achar a capa."))
            Toggle(L("Atualizações (GitHub)"), isOn: $updater.autoCheck); note(L("Pergunta qual é a versão mais nova."))
        }
        SettingsCard(L("Permissões")) {
            permission(L("Calendário"), calService.authorized, "Privacy_Calendars")
            permission(L("Acessibilidade"), axGranted, "Privacy_Accessibility")
            HStack { Text(L("Câmera, áudio e Downloads")); Spacer(); Button(L("Abrir Ajustes do Sistema")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!) } }
        }
    }
    private func permission(_ t: String, _ ok: Bool, _ pane: String) -> some View {
        HStack {
            Text(t); Spacer(); Text(ok ? L("Permitido") : L("Desligado")).foregroundStyle(ok ? Color.green : Color.secondary)
            Button(L("Mudar…")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!) }
        }
    }

    private var updateStatus: String {
        switch updater.status {
        case .idle:
            if let d = updater.lastChecked { return L("Verificado ") + d.formatted(.relative(presentation: .named)) }
            return ""
        case .checking: return L("Verificando…")
        case .upToDate: return L("Você está na versão mais recente")
        case .available(let v): return L("Versão \(v) disponível")
        case .downloading: return L("Baixando…")
        case .installing: return L("Instalando…")
        case .failed(let m): return m
        }
    }
    private var updateStatusColor: Color {
        switch updater.status {
        case .available: return Bubble.rim
        case .failed: return .red
        case .upToDate: return .green
        default: return .secondary
        }
    }
}
extension Notification.Name { static let liveActivitiesChanged = Notification.Name("liveActivitiesChanged") }

/// Bolinha de paleta: vidro escuro com a borda e a luz da cor.
struct PaletteSwatch: View {
    let palette: NotchPalette
    let selected: Bool
    var ring = Color.accentColor
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Circle()
                .fill(LinearGradient(colors: [Color(nsColor: palette.tint), Color(nsColor: palette.deep), Color(nsColor: palette.glow)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(Color(nsColor: palette.rim), lineWidth: 1.5))
                .frame(width: 24, height: 24)
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? ring : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .help(palette.name).accessibilityLabel(palette.name).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Conectar a conta do Spotify (aparelhos do Connect e fila na ordem certa).
/// Letra comum que acompanha a música (beta).
private struct FollowSection: View {
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var follow = LyricFollower.shared
    @LState private var usage = LearnedLyrics.shared.usage()
    var body: some View {
        SettingsCard(L("Letra que acompanha a música (beta)")) {
            Toggle(L("Criar e sincronizar letras ouvindo a música"), isOn: $prefs.lyricFollow).disabled(!prefs.onlineLyrics)
            small(L("Quando a música não tem letra, ou tem uma sem tempo, o NotchFluid ouve a música tocar do começo ao fim, uma vez, e monta a letra completa, na ordem em que foi cantada. O que não está na letra original aparece em itálico, como foi ouvido. Da próxima vez ela já acompanha, sem ouvir de novo. Se você parar depois de 65%, essa parte fica guardada e o resto é completado na próxima vez."))
            small(L("Tudo acontece no seu Mac e só o player é ouvido. Pausa no modo de pouca energia. Ainda erra, principalmente em trechos que se repetem, e não ouve vídeos do navegador."))
            switch follow.status {
            case .needsLanguage(let n): HStack { Text(L("Esta música precisa do pacote de \(n) do macOS")); Spacer(); Button(L("Baixar")) { follow.downloadLanguage() } }
            case .downloading(let n): HStack { Text(L("Baixando \(n)…")); Spacer(); ProgressView().controlSize(.small) }
            case .idle, .listening: EmptyView()
            }
            if usage.songs > 0 {
                HStack {
                    Text(L("Músicas guardadas: \(usage.songs) (\(ByteCountFormatter.string(fromByteCount: Int64(usage.bytes), countStyle: .file)))")); Spacer()
                    Button(L("Apagar todas")) { LearnedLyrics.shared.clear(); usage = LearnedLyrics.shared.usage(); LyricsService.shared.reload() }
                }
            }
        }
        .onAppear { usage = LearnedLyrics.shared.usage() }
    }
    private func small(_ t: String) -> some View { Text(t).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.62)).fixedSize(horizontal: false, vertical: true).containerValue(\.attached, true) }
}

private struct SpotifySection: View {
    @ObservedObject private var s = SpotifyConnect.shared
    @LState private var copied = false
    var body: some View {
        SettingsCard("Spotify Connect") {
            if s.connected {
                HStack { HStack(spacing: 8) { GlyphIcon(.check, size: 16); Text(L("Conectado")) }.foregroundStyle(.green); Spacer(); Button(L("Desconectar")) { s.disconnect() } }
                small(L("Seus aparelhos aparecem em Saída de som, e a fila vem na ordem certa mesmo no aleatório."))
            } else {
                small(L("Toque no Echo, na TV ou no celular direto do NotchFluid e veja a fila na ordem certa, mesmo no aleatório. O Spotify pede que você crie um acesso próprio, grátis de criar, com uma conta Premium. É uma vez só:"))
                HStack { Text(L("1. Crie um app no painel do Spotify, marcando Web API")); Spacer(); Button(L("Abrir painel")) { NSWorkspace.shared.open(URL(string: "https://developer.spotify.com/dashboard")!) } }
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(L("2. Em Redirect URI, cole este endereço")); Text(SpotifyConnect.redirect).font(.caption.monospaced()).foregroundStyle(.secondary) }
                    Spacer()
                    Button(copied ? L("Copiado") : L("Copiar")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(SpotifyConnect.redirect, forType: .string); copied = true }
                }
                TextField(L("3. Cole o Client ID"), text: $s.clientID).textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 30).background(Capsule().fill(.black.opacity(0.28))).overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.8))
                HStack {
                    switch s.state {
                    case .waiting: ProgressView().controlSize(.small); Text(L("Termine o login no navegador")).foregroundStyle(.secondary)
                    case .failed(let m): Text(m).foregroundStyle(.orange)
                    default: if let p = s.problem { Text(p).foregroundStyle(.orange) }
                    }
                    Spacer()
                    if s.state == .waiting { Button(L("Cancelar")) { s.cancel() } } else { Button(L("Conectar")) { s.connect() }.disabled(s.clientID.isEmpty) }
                }
                small(L("O login é na página do Spotify; o NotchFluid nunca vê sua senha."))
            }
        }
    }
    private func small(_ t: String) -> some View { Text(t).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.62)).fixedSize(horizontal: false, vertical: true).containerValue(\.attached, true) }
}
