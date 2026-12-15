import SwiftUI
import AppKit
import ServiceManagement

final class SettingsWindow {
    static let shared = SettingsWindow()
    weak var vm: NotchViewModel?
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = SettingsNSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 560),
                                     styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = "Ajustes do NotchFluid"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(vm: vm))
            w.minSize = NSSize(width: 460, height: 380)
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

struct SettingsView: View {
    var vm: NotchViewModel?
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var updater = Updater.shared
    @AppStorage("openOnHover") private var openOnHover = true
    @AppStorage("hoverDelay") private var hoverDelay = 0.18
    @AppStorage("haptics") private var haptics = true
    @AppStorage("liveActivities") private var liveActivities = false
    @LState private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @LState private var loginError: String?

    var body: some View {
        Form {
            Section("Aparência") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Cor")
                    HStack(spacing: 10) {
                        ForEach(NotchPalette.presets) { p in
                            PaletteSwatch(palette: p, selected: prefs.paletteID == p.id) { prefs.paletteID = p.id }
                        }
                        PaletteSwatch(palette: .custom(NSColor(hex: prefs.customColorHex) ?? .systemBlue),
                                      selected: prefs.paletteID == "custom") { prefs.paletteID = "custom" }
                        ColorPicker("", selection: Binding(
                            get: { Color(nsColor: NSColor(hex: prefs.customColorHex) ?? .systemBlue) },
                            set: { prefs.customColorHex = NSColor($0).hexString; prefs.paletteID = "custom" }
                        ), supportsOpacity: false)
                        .labelsHidden()
                        .help("Escolher uma cor personalizada")
                    }
                    Text(prefs.palette.name).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Arredondamento das bordas")
                    Slider(value: $prefs.roundness, in: 0.5...1.6)
                    Text(roundLabel).frame(width: 56, alignment: .trailing)
                }
                Picker("Vidro", selection: $prefs.frosted) {
                    Text("Transparente").tag(false)
                    Text("Fosco").tag(true)
                }
                .pickerStyle(.segmented)
                HStack {
                    Text("Fundo")
                    Text("Sólido").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $prefs.transparency, in: 0...1)
                    Text("Transparente").font(.caption).foregroundStyle(.secondary)
                    Text("\(Int((prefs.transparency * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
                HStack {
                    Text("Fluidez do líquido")
                    Slider(value: $prefs.fluidity, in: 0...1)
                    Text(fluidLabel).frame(width: 56, alignment: .trailing)
                }
                HStack {
                    Button("Restaurar padrão") { prefs.roundness = 1.0; prefs.transparency = 0.45; prefs.fluidity = 0.5; prefs.paletteID = "oceano"; prefs.frosted = false }
                    Spacer()
                    Button("Pré-visualizar") {
                        guard let vm else { return }
                        vm.previewPinned = true
                        vm.isPinned = true
                        vm.open(.home)
                    }
                }
            }
            Section("Recanto") {
                let ws = prefs.homeWidgets
                ForEach(ws) { w in
                    let i = ws.firstIndex(of: w)!
                    HStack(spacing: 8) {
                        Image(systemName: w.icon).foregroundStyle(w.color).frame(width: 20)
                        Text(w.title)
                        Spacer()
                        Button { moveHome(i, -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless).disabled(i == 0)
                        Button { moveHome(i, 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless).disabled(i == ws.count - 1)
                        Button { prefs.homeWidgets.removeAll { $0 == w } } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless).help("Tirar do Recanto")
                    }
                }
                let missing = HomeWidget.allCases.filter { !ws.contains($0) }
                if !missing.isEmpty {
                    HStack(spacing: 6) {
                        Text("Adicionar").foregroundStyle(.secondary)
                        ForEach(missing) { w in
                            Button { prefs.homeWidgets = ws + [w] } label: { Label(w.title, systemImage: w.icon) }
                                .disabled(!HomeLayout.fits(ws + [w]))
                        }
                    }
                }
                Text("Cabem até 3 ou 4 widgets, conforme a largura de cada um. No notch, passe o mouse no Recanto e clique no lápis para editar ali mesmo.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Restaurar padrão") { prefs.homeWidgets = HomeWidget.defaults }
                    Spacer()
                    Button("Editar no notch") {
                        guard let vm else { return }
                        vm.previewPinned = true
                        vm.isPinned = true
                        vm.open(.home)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            NotificationCenter.default.post(name: .nfEditHome, object: nil)
                        }
                    }
                }
            }
            Section("Relógio") {
                Toggle("Inverter a rolagem no timer", isOn: $prefs.timerScrollInverted)
                Text(prefs.timerScrollInverted
                     ? "Rolar para baixo sobre as horas, os minutos ou os segundos aumenta o tempo."
                     : "Rolar para cima sobre as horas, os minutos ou os segundos aumenta o tempo.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Mídia") {
                Toggle("Mostrar o que está tocando no notch", isOn: $prefs.showMedia)
            }
            Section("Agentes") {
                Toggle("Mostrar agentes no notch", isOn: $prefs.showAgents)
                Toggle("Som ao terminar", isOn: $prefs.agentSound)
                ForEach(AgentKind.allCases) { k in
                    HStack(spacing: 8) {
                        AgentLogo(kind: k, size: 18)
                        Text(k.displayName)
                        Spacer()
                        Text(k.isDetected ? "Detectado" : "Não encontrado")
                            .font(.caption).foregroundStyle(k.isDetected ? Color.green : Color.secondary)
                    }
                }
            }
            Section("Atualizações") {
                HStack {
                    Text("Versão \(Updater.currentVersion)")
                    Spacer()
                    Text(updateStatus).font(.caption).foregroundStyle(updateStatusColor)
                }
                Toggle("Verificar atualizações automaticamente", isOn: $updater.autoCheck)
                Toggle("Instalar automaticamente (quando o notch estiver fechado)", isOn: $updater.autoInstall)
                    .disabled(!updater.autoCheck)
                HStack {
                    Button("Verificar agora") { Task { await updater.check(userInitiated: true) } }
                        .disabled(updater.status == .checking || updater.status == .downloading || updater.status == .installing)
                    Spacer()
                    if case .failed = updater.status {
                        Button("Ver registro") { NSWorkspace.shared.open(Updater.logURL) }
                    }
                    if case .available(let v) = updater.status {
                        Button("Instalar \(v) e reiniciar") { Task { await updater.install() } }
                            .buttonStyle(.borderedProminent)
                    }
                }
                if case .available = updater.status, !updater.releaseNotes.isEmpty {
                    Text(updater.releaseNotes).font(.caption).foregroundStyle(.secondary).lineLimit(6)
                }
            }
            Section("Geral") {
            Toggle("Abrir ao passar o mouse (senão, clique)", isOn: $openOnHover)
            HStack {
                Text("Atraso do hover")
                Slider(value: $hoverDelay, in: 0...0.6)
                Text(String(format: "%.2fs", hoverDelay)).monospacedDigit().frame(width: 44)
            }
            Toggle("Feedback háptico", isOn: $haptics)
            Toggle("Atividades no notch fechado (timer e eventos)", isOn: $liveActivities)
                .onChange(of: liveActivities) { _, _ in NotificationCenter.default.post(name: .liveActivitiesChanged, object: nil) }
            Toggle("Iniciar com o macOS", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginError = nil
                    } catch {
                        loginError = error.localizedDescription
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            if let e = loginError { Text(e).font(.caption).foregroundStyle(.red) }
            HStack {
                Button("Ver boas-vindas de novo") {
                    Settings.didOnboard = false
                    vm?.open(.onboarding)
                }
                Spacer()
                Button("Sair do NotchFluid") { NSApp.terminate(nil) }
            }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 640)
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

    private var roundLabel: String { prefs.roundness < 0.8 ? "Retas" : (prefs.roundness > 1.25 ? "Bolha" : "Padrão") }
    private func moveHome(_ i: Int, _ d: Int) {
        var ws = prefs.homeWidgets
        guard ws.indices.contains(i + d) else { return }
        ws.swapAt(i, i + d)
        prefs.homeWidgets = ws
    }

    private var fluidLabel: String { prefs.fluidity < 0.3 ? "Firme" : (prefs.fluidity > 0.7 ? "Gelatinoso" : "Padrão") }
}
extension Notification.Name { static let liveActivitiesChanged = Notification.Name("liveActivitiesChanged") }


/// Bolinha de paleta: vidro escuro com a borda e a luz da cor.
private struct PaletteSwatch: View {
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
