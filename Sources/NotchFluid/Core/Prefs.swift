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
    /// Vidro fosco (desfoca o que está atrás, mais legível) em vez da lente transparente.
    @Published var frosted: Bool { didSet { d.set(frosted, forKey: "frosted") } }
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
    private init() {
        roundness    = d.object(forKey: "roundness") as? Double ?? 1.0
        transparency = d.object(forKey: "transparencyV2") as? Double ?? 0.45
        fluidity     = d.object(forKey: "fluidity") as? Double ?? 0.5
        frosted      = d.object(forKey: "frosted") as? Bool ?? false
        timerScrollInverted = d.bool(forKey: "timerScrollInverted")
        paletteID    = d.string(forKey: "paletteID") ?? "oceano"
        customColorHex = d.string(forKey: "customColorHex") ?? "3D7BFF"
        showAgents   = d.object(forKey: "showAgents") as? Bool ?? true
        showMedia    = d.object(forKey: "showMedia") as? Bool ?? true
        agentSound   = d.object(forKey: "agentSound") as? Bool ?? true
        pinnedModule = d.string(forKey: "pinnedModule") ?? "home"
        homeWidgetIDs = d.stringArray(forKey: "homeWidgets") ?? HomeWidget.defaults.map(\.rawValue)
    }
}
