import SwiftUI
import Combine
final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let d = UserDefaults.standard
    /// 0.5 = cantos mais retos … 1.0 = padrão … 1.6 = bem redondo
    @Published var roundness: Double { didSet { d.set(roundness, forKey: "roundness") } }
    /// 0 = cor sólida … 1 = vidro totalmente transparente (padrão 0.45)
    @Published var transparency: Double { didSet { d.set(transparency, forKey: "transparencyV2") } }
    /// 0 = firme e rápido … 1 = bem líquido/gelatinoso (padrão 0.5)
    @Published var fluidity: Double { didSet { d.set(fluidity, forKey: "fluidity") } }
    /// Estilo do vidro: dinâmico (preto no topo que se dissolve em vidro), transparente (lente limpa) ou fosco.
    @Published var glassStyle: GlassStyle { didSet { d.set(glassStyle.rawValue, forKey: "glassStyle") } }
    /// Vidro dinâmico: até onde o preto desce (0 = só na faixa do notch … 1 = quase até a base).
    @Published var glassDepth: Double { didSet { d.set(glassDepth, forKey: "glassDepth") } }
    /// Vidro dinâmico: suavidade da passagem do preto para o vidro (0 = curta … 1 = bem longa).
    @Published var glassSoftness: Double { didSet { d.set(glassSoftness, forKey: "glassSoftness") } }
    /// Inverte a rolagem sobre os números do timer (padrão: rolar para cima aumenta).
    @Published var timerScrollInverted: Bool { didSet { d.set(timerScrollInverted, forKey: "timerScrollInverted") } }
    /// Paleta de cores da bolha (id de NotchPalette.presets ou "custom").
    @Published var paletteID: String { didSet { d.set(paletteID, forKey: "paletteID") } }
    /// Cor escolhida para a paleta personalizada (hex RRGGBB).
    @Published var customColorHex: String { didSet { d.set(customColorHex, forKey: "customColorHex") } }
    var palette: NotchPalette {
        if paletteID == "custom" { return .custom(NSColor(hex: customColorHex) ?? .systemBlue) }
        return NotchPalette.presets.first { $0.id == paletteID } ?? NotchPalette.presets[0]
    }
    @Published var showAgents: Bool { didSet { d.set(showAgents, forKey: "showAgents") } }
    @Published var agentSound: Bool { didSet { d.set(agentSound, forKey: "agentSound") } }
    @Published var showMedia: Bool { didSet { d.set(showMedia, forKey: "showMedia") } }
    /// Módulo exibido ao abrir o notch (escolhido na grade). rawValue de NotchTab.
    @Published var pinnedModule: String { didSet { d.set(pinnedModule, forKey: "pinnedModule") } }
    var pinnedTab: NotchTab { NotchTab(rawValue: pinnedModule) ?? .home }
    /// Widgets do Recanto, na ordem em que aparecem (rawValues de HomeWidget).
    @Published var homeWidgetIDs: [String] { didSet { d.set(homeWidgetIDs, forKey: "homeWidgets") } }
    var homeWidgets: [HomeWidget] {
        get { homeWidgetIDs.compactMap(HomeWidget.init(rawValue:)) }
        set { homeWidgetIDs = newValue.map(\.rawValue) }
    }
    /// Largura escolhida para cada widget do Recanto na galeria (pt).
    @Published var homeWidths: [String: Double] { didSet { d.set(homeWidths, forKey: "homeWidths") } }

    // Calendário
    @Published var calStyle: CalendarStyle { didSet { d.set(calStyle.rawValue, forKey: "calStyle") } }
    @Published var calReminders: Bool { didSet { d.set(calReminders, forKey: "calReminders") } }
    @Published var calWeekNumber: Bool { didSet { d.set(calWeekNumber, forKey: "calWeekNumber") } }
    /// Calendários escondidos (identificadores do EventKit).
    @Published var calHidden: [String] { didSet { d.set(calHidden, forKey: "calHidden") } }

    // Avisos no notch
    @Published var alertVolume: Bool { didSet { d.set(alertVolume, forKey: "alertVolume") } }
    @Published var alertBrightness: Bool { didSet { d.set(alertBrightness, forKey: "alertBrightness") } }
    @Published var alertBattery: Bool { didSet { d.set(alertBattery, forKey: "alertBattery") } }
    @Published var alertDownloads: Bool { didSet { d.set(alertDownloads, forKey: "alertDownloads") } }
    @Published var alertMessages: Bool { didSet { d.set(alertMessages, forKey: "alertMessages") } }
    /// Assume as teclas de volume e brilho para o indicador do macOS não aparecer junto (Acessibilidade).
    @Published var replaceSystemHUD: Bool { didSet { d.set(replaceSystemHUD, forKey: "replaceSystemHUD") } }
    @Published var segmentedLevel: Bool { didSet { d.set(segmentedLevel, forKey: "segmentedLevel") } }

    /// Responder aos agentes pelo notch (instala um hook no Claude Code).
    @Published var agentReply: Bool { didSet { d.set(agentReply, forKey: "agentReply") } }
    /// Aprovar ou negar comandos dos agentes pelo notch (hook do Claude Code e do Codex).
    /// Mostra a pergunta no notch mesmo com o app do agente na frente.
    @Published var agentAskAlways = UserDefaults.standard.bool(forKey: "agentAskAlways") { didSet { UserDefaults.standard.set(agentAskAlways, forKey: "agentAskAlways") } }
    @Published var agentApprove: Bool { didSet { d.set(agentApprove, forKey: "agentApprove") } }
    /// Mouse sobre as asas: recolhe para dar acesso aos ícones da barra de menus que estão atrás.
    @Published var wingsYield: Bool { didSet { d.set(wingsYield, forKey: "wingsYield") } }

    // Tela bloqueada
    @Published var lockScreen: Bool { didSet { d.set(lockScreen, forKey: "lockScreen") } }
    @Published var lockMusic: Bool { didSet { d.set(lockMusic, forKey: "lockMusic") } }
    @Published var lockTimers: Bool { didSet { d.set(lockTimers, forKey: "lockTimers") } }

    // O que sai do Mac (só isto, além da checagem de atualizações)
    /// Buscar letras na LRCLIB (envia título, artista, álbum e duração).
    @Published var onlineLyrics: Bool { didSet { d.set(onlineLyrics, forKey: "onlineLyrics") } }
    /// Beta: letra comum acompanha a música, ouvindo o player no próprio Mac. Desligado por padrão.
    @Published var lyricFollow: Bool { didSet { d.set(lyricFollow, forKey: "lyricFollow") } }
    /// Buscar músicas e álbuns do artista na iTunes Search (envia o nome do artista). Desligado por padrão.
    @Published var onlineArtist: Bool { didSet { d.set(onlineArtist, forKey: "onlineArtist") } }

    /// Ler a lista de reprodução do player (consulta a página pública dela no Spotify ou no YouTube). Desligado por padrão.
    @Published var onlineQueue: Bool { didSet { d.set(onlineQueue, forKey: "onlineQueue") } }

    /// Capas animadas do Apple Music na tela cheia (pergunta à Apple pelo álbum). Desligado até a pessoa escolher.
    @Published var motionCover: Bool { didSet { d.set(motionCover, forKey: "motionCover"); motionAsked = true } }
    /// Já escolheu? Enquanto não, a tela cheia oferece uma vez.
    @Published var motionAsked: Bool { didSet { d.set(motionAsked, forKey: "motionAsked") } }

    private init() {
        roundness    = d.object(forKey: "roundness") as? Double ?? 1.0
        transparency = d.object(forKey: "transparencyV2") as? Double ?? 0.45
        fluidity     = d.object(forKey: "fluidity") as? Double ?? 0.5
        // quem já tinha escolhido o fosco continua nele; os outros passam para o vidro dinâmico
        glassStyle   = d.string(forKey: "glassStyle").flatMap(GlassStyle.init(rawValue:)) ?? (d.bool(forKey: "frosted") ? .frosted : .dynamic)
        glassDepth   = d.object(forKey: "glassDepth") as? Double ?? 0.75
        glassSoftness = d.object(forKey: "glassSoftness") as? Double ?? 0.65
        timerScrollInverted = d.bool(forKey: "timerScrollInverted")
        paletteID    = d.string(forKey: "paletteID") ?? "oceano"
        customColorHex = d.string(forKey: "customColorHex") ?? "3D7BFF"
        showAgents   = d.object(forKey: "showAgents") as? Bool ?? true
        showMedia    = d.object(forKey: "showMedia") as? Bool ?? true
        agentSound   = d.object(forKey: "agentSound") as? Bool ?? true
        pinnedModule = d.string(forKey: "pinnedModule") ?? "home"
        homeWidgetIDs = d.stringArray(forKey: "homeWidgets") ?? HomeWidget.defaults.map(\.rawValue)
        homeWidths   = d.dictionary(forKey: "homeWidths") as? [String: Double] ?? [:]
        func flag(_ k: String, _ def: Bool) -> Bool { UserDefaults.standard.object(forKey: k) as? Bool ?? def }
        calStyle     = d.string(forKey: "calStyle").flatMap(CalendarStyle.init(rawValue:)) ?? .month
        calReminders = flag("calReminders", false)
        calWeekNumber = flag("calWeekNumber", true)
        calHidden    = d.stringArray(forKey: "calHidden") ?? []
        alertVolume  = flag("alertVolume", true)
        alertBrightness = flag("alertBrightness", true)
        alertBattery = flag("alertBattery", true)
        alertDownloads = flag("alertDownloads", false)      // pede acesso à pasta Downloads: liga no onboarding/Ajustes
        alertMessages = flag("alertMessages", false)        // pede Acessibilidade
        replaceSystemHUD = flag("replaceSystemHUD", false)
        segmentedLevel = flag("segmentedLevel", true)
        agentReply   = flag("agentReply", false)            // mexe na configuração do agente: só com o sim da pessoa
        agentApprove = flag("agentApprove", false)
        wingsYield   = flag("wingsYield", true)
        lockScreen   = flag("lockScreen", true)
        lockMusic    = flag("lockMusic", true)
        lockTimers   = flag("lockTimers", true)
        onlineLyrics = flag("onlineLyrics", true)
        lyricFollow  = flag("lyricFollow", false)
        onlineArtist = flag("onlineArtist", false)
        onlineQueue  = flag("onlineQueue", false)
        motionCover  = flag("motionCover", false)
        motionAsked  = flag("motionAsked", false)
    }

    func resetAppearance() {
        roundness = 1.0; transparency = 0.45; fluidity = 0.5; paletteID = "oceano"
        glassStyle = .dynamic; glassDepth = 0.75; glassSoftness = 0.65
    }
}

enum GlassStyle: String, CaseIterable, Identifiable {
    case dynamic, clear, frosted
    var id: String { rawValue }
    var title: String { switch self { case .dynamic: L("Dinâmico"); case .clear: L("Transparente"); case .frosted: L("Fosco") } }
}

enum CalendarStyle: String, CaseIterable, Identifiable {
    case agenda, week, month
    var id: String { rawValue }
    var title: String { switch self { case .agenda: L("Agenda"); case .week: L("Semana"); case .month: L("Mês") } }
    var icon: String { switch self { case .agenda: "list.bullet"; case .week: "calendar.day.timeline.left"; case .month: "calendar" } }
}
