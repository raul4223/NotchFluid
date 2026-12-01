import SwiftUI
import Combine
final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let d = UserDefaults.standard
    /// 0.5 = cantos mais retos … 1.0 = padrão … 1.6 = bem redondo
    @Published var roundness: Double { didSet { d.set(roundness, forKey: "roundness") } }
    /// 0 = vidro escuro quase opaco … 1 = bem transparente (padrão 0.35)
    @Published var transparency: Double { didSet { d.set(transparency, forKey: "transparency") } }
    /// 0 = firme e rápido … 1 = bem líquido/gelatinoso (padrão 0.5)
    @Published var fluidity: Double { didSet { d.set(fluidity, forKey: "fluidity") } }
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
    private init() {
        roundness    = d.object(forKey: "roundness") as? Double ?? 1.0
        transparency = d.object(forKey: "transparency") as? Double ?? 0.35
        fluidity     = d.object(forKey: "fluidity") as? Double ?? 0.5
        paletteID    = d.string(forKey: "paletteID") ?? "oceano"
        customColorHex = d.string(forKey: "customColorHex") ?? "3D7BFF"
        showAgents   = d.object(forKey: "showAgents") as? Bool ?? true
        showMedia    = d.object(forKey: "showMedia") as? Bool ?? true
        agentSound   = d.object(forKey: "agentSound") as? Bool ?? true
        pinnedModule = d.string(forKey: "pinnedModule") ?? "home"
    }
}
