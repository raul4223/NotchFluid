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
            let w = SettingsNSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 600),
                                     styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = "Ajustes do NotchFluid"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(vm: vm, section: section ?? .look))
            w.minSize = NSSize(width: 680, height: 420)
            window = w
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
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
        case .look: "Aparência"; case .home: "Recanto"; case .music: "Música"; case .calendar: "Calendário"; case .alerts: "Avisos"
        case .lock: "Tela bloqueada"; case .agents: "Agentes"; case .general: "Geral"; case .privacy: "Privacidade"
        }
    }
    var icon: (String, Color) {
        switch self {
        case .look: ("paintbrush.fill", .blue); case .home: ("square.grid.2x2.fill", .indigo); case .music: ("music.note", .pink)
        case .calendar: ("calendar", .red); case .alerts: ("bell.badge.fill", .orange); case .lock: ("lock.fill", .gray)
        case .agents: ("sparkles", .purple); case .general: ("gearshape.fill", .gray); case .privacy: ("hand.raised.fill", .green)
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

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 2) {
                ForEach(SettingsSection.allCases) { s in
                    Button { section = s } label: {
                        HStack(spacing: 9) {
                            Image(systemName: s.icon.0).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).frame(width: 22, height: 22)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(s.icon.1.gradient))
                            Text(s.title).font(.system(size: 13)).foregroundStyle(section == s ? Color.white : Color.primary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8).frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(section == s ? Color.accentColor : .clear)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(section == s ? .isSelected : [])
                }
                Spacer()
                Text("NotchFluid \(Updater.currentVersion)").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(10).frame(width: 184).background(.background.secondary)
            Divider()
            Form {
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
            .formStyle(.grouped).id(section)
        }
        .frame(minWidth: 680, minHeight: 420)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in axGranted = Accessibility.granted }
        .onAppear { calService.refresh(); cal.load() }
    }

    private func note(_ t: String) -> some View { Text(t).font(.caption).foregroundStyle(.secondary) }
    private func preview() {
        guard let vm else { return }
        vm.previewPinned = true; vm.isPinned = true; vm.open(.home)
    }

    // MARK: Aparência
    @ViewBuilder private var look: some View {
        Section("Vidro") {
            HStack(spacing: 12) {
                ForEach(GlassStyle.allCases) { s in
                    Button { prefs.glassStyle = s } label: {
                        VStack(spacing: 6) {
                            GlassSample(style: s).frame(height: 64)
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(prefs.glassStyle == s ? Color.accentColor : .clear, lineWidth: 2.5))
                            Text(s.title).font(.caption)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if prefs.glassStyle == .dynamic {
                slider("Altura do preto", $prefs.glassDepth, "Só no topo", "Quase tudo")
                slider("Suavidade do degradê", $prefs.glassSoftness, "Curta", "Longa")
                note("O preto sai do notch e se dissolve em vidro até a base.")
            }
            slider("Transparência", $prefs.transparency, "Sólido", "Transparente")
        }
        Section("Cor") {
            HStack(spacing: 10) {
                ForEach(NotchPalette.presets) { p in PaletteSwatch(palette: p, selected: prefs.paletteID == p.id) { prefs.paletteID = p.id } }
                PaletteSwatch(palette: .custom(NSColor(hex: prefs.customColorHex) ?? .systemBlue), selected: prefs.paletteID == "custom") { prefs.paletteID = "custom" }
                ColorPicker("", selection: Binding(get: { Color(nsColor: NSColor(hex: prefs.customColorHex) ?? .systemBlue) },
                                                   set: { prefs.customColorHex = NSColor($0).hexString; prefs.paletteID = "custom" }), supportsOpacity: false)
                    .labelsHidden().help("Escolher uma cor personalizada")
                Spacer()
                Text(prefs.palette.name).foregroundStyle(.secondary)
            }
        }
        Section("Forma e movimento") {
            slider("Cantos", $prefs.roundness, "Retos", "Bolha", 0.5...1.6)
            slider("Fluidez", $prefs.fluidity, "Firme", "Gelatinosa")
        }
        Section {
            HStack { Button("Restaurar padrão") { prefs.resetAppearance() }; Spacer(); Button("Ver no notch", action: preview) }
        }
    }
    private func slider(_ t: String, _ v: Binding<Double>, _ a: String, _ b: String, _ r: ClosedRange<Double> = 0...1) -> some View {
        LabeledContent(t) {
            HStack(spacing: 8) {
                Text(a).font(.caption).foregroundStyle(.secondary).frame(width: 66, alignment: .trailing)
                Slider(value: v, in: r).labelsHidden().accessibilityLabel(t)
                Text(b).font(.caption).foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
            }
            .frame(width: 320)
        }
    }

    // MARK: Recanto
    @ViewBuilder private var home: some View {
        Section("Widgets") {
            ForEach(prefs.homeWidgets) { w in Label { Text(w.title) } icon: { Image(systemName: w.icon).foregroundStyle(w.color) } }
            if prefs.homeWidgets.isEmpty { Text("Nenhum widget escolhido").foregroundStyle(.secondary) }
            HStack { note("Na galeria você arrasta, redimensiona e vê a prévia de cada um."); Spacer(); Button("Abrir a galeria…") { GalleryWindow.shared.show() }.buttonStyle(.borderedProminent) }
        }
        Section("Relógio") {
            Toggle("Inverter a rolagem no timer", isOn: $prefs.timerScrollInverted)
            note("Rolar para \(prefs.timerScrollInverted ? "baixo" : "cima") sobre as horas, os minutos ou os segundos aumenta o tempo.")
        }
    }

    // MARK: Música
    @ViewBuilder private var music: some View {
        Section {
            Toggle("Mostrar o que está tocando no notch", isOn: $prefs.showMedia)
            Toggle("Buscar letras na internet", isOn: $prefs.onlineLyrics)
            Toggle("Buscar músicas e álbuns do artista", isOn: $prefs.onlineArtist)
            Toggle("Mostrar a lista de reprodução do player", isOn: $prefs.onlineQueue)
            note("As letras vêm da LRCLIB e recebem só título, artista, álbum e duração. O artista vem da busca do iTunes e recebe só o nome dele. A lista vem da página pública dela no Spotify ou no YouTube, sem login.")
        }
        SpotifySection()
        Section("Tela cheia") {
            HStack { Text("Abrir com ⌥⌘P ou clicando na capa"); Spacer(); Button("Abrir agora") { FullscreenPlayer.shared.show() } }
            Toggle("Capas animadas do Apple Music", isOn: $prefs.motionCover)
            note("Servem para qualquer player, quando o álbum tem uma. Envia à Apple só a música e o álbum.")
            note("Espaço pausa, as setas trocam de música e mudam o volume, Esc sai.")
        }
    }

    // MARK: Calendário
    @ViewBuilder private var calendar: some View {
        Section {
            Picker("Visualização", selection: $prefs.calStyle) { ForEach(CalendarStyle.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            Toggle("Mostrar o número da semana", isOn: $prefs.calWeekNumber)
            Toggle("Mostrar lembretes", isOn: Binding(get: { prefs.calReminders }, set: { on in
                if on { cal.requestReminders { ok in prefs.calReminders = ok } } else { prefs.calReminders = false }
            }))
        }
        Section("Calendários") {
            if !calService.authorized {
                HStack { Text("Sem acesso ao Calendário").foregroundStyle(.secondary); Spacer(); Button("Permitir…") {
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
        Section("Volume e brilho") {
            Toggle("Mostrar o volume no notch", isOn: $prefs.alertVolume)
            Toggle("Mostrar o brilho no notch", isOn: $prefs.alertBrightness)
            Toggle("Barra em segmentos", isOn: $prefs.segmentedLevel)
            Toggle("Esconder o indicador do macOS", isOn: ax($prefs.replaceSystemHUD))
            if prefs.replaceSystemHUD && !axGranted { axRow } else { note("O NotchFluid assume só as teclas de volume e brilho. O que você digita não passa por ele.") }
        }
        Section("Sistema") {
            Toggle("Bateria do Mac e dos acessórios", isOn: $prefs.alertBattery)
            Toggle("Downloads concluídos", isOn: $prefs.alertDownloads)
        }
        Section("Mensagens (beta)") {
            Toggle("Ver e responder mensagens pelo notch", isOn: ax($prefs.alertMessages))
            if prefs.alertMessages && !axGranted { axRow }
            note("Funciona com Mensagens, WhatsApp, Telegram, Signal, Slack e Discord. Lê o aviso que o macOS mostra no canto da tela, então as notificações do app precisam estar ligadas em formato de faixa ou alerta. Nada é guardado. Se o app não aceitar a resposta pelo aviso, o texto é copiado e a conversa se abre.")
        }
    }
    private var axRow: some View {
        HStack { Label("Falta permitir a Acessibilidade", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange); Spacer(); Button("Permitir…") { Accessibility.openPane() } }
    }
    private func ax(_ b: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { b.wrappedValue }, set: { b.wrappedValue = $0; if $0 && !Accessibility.granted { Accessibility.request() } })
    }

    // MARK: Tela bloqueada
    @ViewBuilder private var lock: some View {
        Section {
            Toggle("Mostrar na tela bloqueada", isOn: $prefs.lockScreen)
            Toggle("Música tocando", isOn: $prefs.lockMusic).disabled(!prefs.lockScreen)
            Toggle("Timer, cronômetro e ficar acordado", isOn: $prefs.lockTimers).disabled(!prefs.lockScreen)
            HStack { note("Qualquer pessoa na frente do Mac vê estes cartões."); Spacer()
                Button("Ver prévia") { LockScreen.shared.show(locked: false); DispatchQueue.main.asyncAfter(deadline: .now() + 5) { LockScreen.shared.hide() } } }
        }
    }

    // MARK: Agentes
    @ViewBuilder private var agents: some View {
        Section {
            Toggle("Mostrar agentes no notch", isOn: $prefs.showAgents)
            Toggle("Som ao terminar ou perguntar", isOn: $prefs.agentSound)
        }
        Section("Responder pelo notch") {
            Toggle("Responder e escolher opções", isOn: $prefs.agentReply)
            note("Passe o mouse numa sessão e clique em Responder. Quando o Claude fizer uma pergunta, as opções aparecem no notch. Se você já estiver no app do agente, a pergunta aparece lá.")
            Toggle("Permitir ou negar comandos", isOn: $prefs.agentApprove)
            note("Claude e Codex. No Codex, abra o terminal, digite /hooks e confirme o NotchFluid uma vez.")
            if let e = bridge.lastError { Label(e, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange) }
            note("Ao ligar, o app acrescenta uma entrada na configuração do Claude Code (e do Codex, para permissões) e guarda uma cópia do arquivo. Ao desligar, retira. Tudo acontece dentro do Mac.")
        }
        Section("Agentes") {
            ForEach(AgentKind.allCases) { k in
                HStack(spacing: 8) {
                    AgentLogo(kind: k, size: 18); Text(k.displayName); Spacer()
                    Text(k.isDetected ? "Detectado" : "Não encontrado").font(.caption).foregroundStyle(k.isDetected ? Color.green : Color.secondary)
                }
            }
        }
    }

    // MARK: Geral
    @ViewBuilder private var general: some View {
        Section("Abrir o notch") {
            Toggle("Abrir ao passar o mouse (senão, clique)", isOn: $openOnHover)
            LabeledContent("Atraso") { HStack { Slider(value: $hoverDelay, in: 0...0.6).labelsHidden(); Text(String(format: "%.2f s", hoverDelay)).monospacedDigit().frame(width: 48) } }.disabled(!openOnHover)
            Toggle("Liberar os ícones atrás do notch", isOn: $prefs.wingsYield)
            note("Com música ou agente ativo, passar o mouse nas laterais recolhe o notch para você clicar na barra de menus.")
            Toggle("Resposta tátil", isOn: $haptics)
            Toggle("Timer, eventos e ficar acordado no notch fechado", isOn: $liveActivities)
                .onChange(of: liveActivities) { _, _ in NotificationCenter.default.post(name: .liveActivitiesChanged, object: nil) }
            Toggle("Iniciar com o macOS", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; loginError = nil }
                    catch { loginError = error.localizedDescription; launchAtLogin = SMAppService.mainApp.status == .enabled }
                }
            if let e = loginError { Text(e).font(.caption).foregroundStyle(.red) }
        }
        Section("Atualizações") {
            HStack { Text("Versão \(Updater.currentVersion)"); Spacer(); Text(updateStatus).font(.caption).foregroundStyle(updateStatusColor) }
            Toggle("Verificar automaticamente", isOn: $updater.autoCheck)
            Toggle("Instalar automaticamente (com o notch fechado)", isOn: $updater.autoInstall).disabled(!updater.autoCheck)
            HStack {
                Button("Verificar agora") { Task { await updater.check(userInitiated: true) } }
                    .disabled(updater.status == .checking || updater.status == .downloading || updater.status == .installing)
                Spacer()
                if case .failed = updater.status { Button("Ver registro") { NSWorkspace.shared.open(Updater.logURL) } }
                if case .available(let v) = updater.status { Button("Instalar \(v) e reiniciar") { Task { await updater.install() } }.buttonStyle(.borderedProminent) }
            }
            if case .available = updater.status, !updater.releaseNotes.isEmpty { Text(updater.releaseNotes).font(.caption).foregroundStyle(.secondary).lineLimit(6) }
        }
        Section {
            HStack {
                Button("Ver as boas-vindas de novo") { Settings.onboardingDone = false; vm?.open(.onboarding) }
                Spacer()
                Button("Sair do NotchFluid") { NSApp.terminate(nil) }
            }
        }
    }

    // MARK: Privacidade
    @ViewBuilder private var privacy: some View {
        Section {
            Label { VStack(alignment: .leading, spacing: 3) {
                Text("Tudo fica no seu Mac").font(.headline)
                Text("Sem conta, servidor, anúncio ou rastreamento. Notas, arquivos, agenda, mensagens, som e câmera nunca são enviados.").font(.callout).foregroundStyle(.secondary)
            } } icon: { Image(systemName: "lock.shield.fill").font(.title2).foregroundStyle(.green) }
        }
        Section("O que usa a internet") {
            Toggle("Letras (LRCLIB)", isOn: $prefs.onlineLyrics); note("Envia título, artista, álbum e duração da música.")
            Toggle("Artista (busca do iTunes)", isOn: $prefs.onlineArtist); note("Envia só o nome do artista.")
            Toggle("Lista de reprodução (Spotify e YouTube)", isOn: $prefs.onlineQueue); note("Pede a página pública da lista e as capas, sem login nem cookies.")
            HStack { Text("Spotify Connect"); Spacer(); Text(SpotifyConnect.shared.connected ? "Conectado" : "Desligado").foregroundStyle(.secondary) }; note("Só se você conectar sua conta em Música: lê os aparelhos e a fila. O acesso fica nas Chaves deste Mac.")
            Toggle("Capas animadas (Apple Music)", isOn: $prefs.motionCover); note("Envia título, artista e álbum da música para achar a capa.")
            Toggle("Atualizações (GitHub)", isOn: $updater.autoCheck); note("Pergunta qual é a versão mais nova.")
        }
        Section("Permissões") {
            permission("Calendário", calService.authorized, "Privacy_Calendars")
            permission("Acessibilidade", axGranted, "Privacy_Accessibility")
            HStack { Text("Câmera, áudio e Downloads"); Spacer(); Button("Abrir Ajustes do Sistema") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!) } }
        }
    }
    private func permission(_ t: String, _ ok: Bool, _ pane: String) -> some View {
        HStack {
            Text(t); Spacer(); Text(ok ? "Permitido" : "Desligado").foregroundStyle(ok ? Color.green : Color.secondary)
            Button("Mudar…") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!) }
        }
    }

    private var updateStatus: String {
        switch updater.status {
        case .idle:
            if let d = updater.lastChecked { return "Verificado " + d.formatted(.relative(presentation: .named)) }
            return ""
        case .checking: return "Verificando…"
        case .upToDate: return "Você está na versão mais recente"
        case .available(let v): return "Versão \(v) disponível"
        case .downloading: return "Baixando…"
        case .installing: return "Instalando…"
        case .failed(let m): return m
        }
    }
    private var updateStatusColor: Color {
        switch updater.status {
        case .available: return .blue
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
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Circle()
                .fill(LinearGradient(colors: [Color(nsColor: palette.tint), Color(nsColor: palette.deep), Color(nsColor: palette.glow)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(Color(nsColor: palette.rim), lineWidth: 1.5))
                .frame(width: 24, height: 24)
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .help(palette.name)
    }
}

/// Conectar a conta do Spotify (aparelhos do Connect e fila na ordem certa).
private struct SpotifySection: View {
    @ObservedObject private var s = SpotifyConnect.shared
    @LState private var copied = false
    var body: some View {
        Section("Spotify Connect") {
            if s.connected {
                HStack { Label("Conectado", systemImage: "checkmark.circle.fill").foregroundStyle(.green); Spacer(); Button("Desconectar") { s.disconnect() } }
                small("Seus aparelhos aparecem em Saída de som, e a fila vem na ordem certa mesmo no aleatório.")
            } else {
                small("Toque no Echo, na TV ou no celular direto do NotchFluid e veja a fila na ordem certa, mesmo no aleatório. O Spotify pede que você crie um acesso próprio, grátis de criar, com uma conta Premium. É uma vez só:")
                HStack { Text("1. Crie um app no painel do Spotify, marcando Web API"); Spacer(); Button("Abrir painel") { NSWorkspace.shared.open(URL(string: "https://developer.spotify.com/dashboard")!) } }
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text("2. Em Redirect URI, cole este endereço"); Text(SpotifyConnect.redirect).font(.caption.monospaced()).foregroundStyle(.secondary) }
                    Spacer()
                    Button(copied ? "Copiado" : "Copiar") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(SpotifyConnect.redirect, forType: .string); copied = true }
                }
                TextField("3. Cole o Client ID", text: $s.clientID)
                HStack {
                    switch s.state {
                    case .waiting: ProgressView().controlSize(.small); Text("Termine o login no navegador").foregroundStyle(.secondary)
                    case .failed(let m): Text(m).foregroundStyle(.orange)
                    default: if let p = s.problem { Text(p).foregroundStyle(.orange) }
                    }
                    Spacer()
                    if s.state == .waiting { Button("Cancelar") { s.cancel() } } else { Button("Conectar") { s.connect() }.disabled(s.clientID.isEmpty) }
                }
                small("O login é na página do Spotify; o NotchFluid nunca vê sua senha.")
            }
        }
    }
    private func small(_ t: String) -> some View { Text(t).font(.caption).foregroundStyle(.secondary) }
}
