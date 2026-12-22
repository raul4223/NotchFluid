import SwiftUI

/// Widgets que podem morar no Recanto. A ordem e a seleção ficam em `Prefs.homeWidgets`.
enum HomeWidget: String, CaseIterable, Identifiable {
    case notes, mirror, timer, media, agents, calendar, system, batteries, downloads, awake
    var id: String { rawValue }

    static let defaults: [HomeWidget] = [.notes, .mirror, .timer]

    var title: String {
        switch self {
        case .notes: L("Notas")
        case .mirror: L("Espelho")
        case .timer: L("Relógio")
        case .media: L("Mídia")
        case .agents: L("Agentes")
        case .calendar: L("Calendário")
        case .system: L("Sistema")
        case .batteries: L("Baterias")
        case .downloads: "Downloads"
        case .awake: L("Ficar acordado")
        }
    }
    var icon: String {
        switch self {
        case .notes: "note.text"
        case .mirror: "web.camera"
        case .timer: "timer"
        case .media: "music.note"
        case .agents: "sparkles"
        case .calendar: "calendar"
        case .system: "gauge.with.dots.needle.50percent"
        case .batteries: "battery.75percent"
        case .downloads: "arrow.down.circle"
        case .awake: "cup.and.saucer.fill"
        }
    }
    var color: Color {
        switch self {
        case .notes: Color(red: 1, green: 0.82, blue: 0.3)
        case .mirror: .white
        case .timer: NotchModule.timer.color
        case .media: NotchModule.media.color
        case .agents: Color(red: 0.75, green: 0.6, blue: 1)
        case .calendar: NotchModule.calendar.color
        case .system: Color(red: 0.4, green: 0.8, blue: 1)
        case .batteries: BatteryColor.ok
        case .downloads: Color.nfBlue
        case .awake: ClockColors.orange
        }
    }
    var subtitle: String {
        switch self {
        case .notes: L("Anote sem sair do que está fazendo")
        case .mirror: L("Confira a câmera antes da chamada")
        case .timer: L("Timer e cronômetro")
        case .media: L("O que está tocando, em qualquer app")
        case .agents: L("Claude, Codex e outros trabalhando")
        case .calendar: L("Eventos do dia e o mês")
        case .system: L("CPU, memória, bateria e disco")
        case .batteries: L("Mac, fones, teclado e mouse")
        case .downloads: L("Os arquivos mais recentes")
        case .awake: L("Impede a tela de apagar")
        }
    }
    enum Category: String, CaseIterable, Identifiable {
        case all, productivity, media, system
        var id: String { rawValue }
        var title: String { switch self { case .all: L("Todos"); case .productivity: L("Produtividade"); case .media: L("Mídia"); case .system: L("Sistema") } }
    }
    var category: Category {
        switch self {
        case .notes, .timer, .calendar, .agents: .productivity
        case .media, .mirror: .media
        case .system, .batteries, .downloads, .awake: .system
        }
    }
    /// Largura mínima (abaixo disso o conteúdo quebra) e a preferida.
    var minWidth: CGFloat {
        switch self {
        case .notes: 220
        case .mirror: 150
        case .timer: 264
        case .media: 230
        case .agents: 190
        case .calendar: 200
        case .system: 170
        case .batteries: 200
        case .downloads: 190
        case .awake: 160
        }
    }
    var preferredWidth: CGFloat {
        switch self {
        case .notes: 330
        case .mirror: 150
        case .timer: 300
        case .media: 300
        case .agents: 240
        case .calendar: 260
        case .system: 210
        case .batteries: 240
        case .downloads: 240
        case .awake: 190
        }
    }
    var flexible: Bool { self != .mirror }
}

enum HomeLayout {
    static let spacing: CGFloat = 12
    /// Largura útil do Recanto: notch aberto menos o recuo lateral do conteúdo.
    static var available: CGFloat { NotchMetrics.openSize.width - 68 }

    static func minTotal(_ ws: [HomeWidget]) -> CGFloat {
        ws.reduce(0) { $0 + $1.minWidth } + spacing * CGFloat(max(ws.count - 1, 0))
    }
    static func fits(_ ws: [HomeWidget]) -> Bool { minTotal(ws) <= available }

    /// Larguras de cada widget: parte da escolhida na galeria (ou da preferida); se não couber, encolhe até a
    /// mínima; se sobrar espaço, crescem só os que a pessoa não redimensionou.
    static func widths(_ ws: [HomeWidget], in avail: CGFloat, custom: [String: Double] = Prefs.shared.homeWidths) -> [CGFloat] {
        guard !ws.isEmpty else { return [] }
        let room = avail - spacing * CGFloat(ws.count - 1)
        let prefs = ws.map { w in max(w.minWidth, custom[w.rawValue].map { CGFloat($0) } ?? w.preferredWidth) }
        let pref = prefs.reduce(0, +)
        let mins = ws.reduce(0) { $0 + $1.minWidth }
        if pref > room {
            let k = max(0, min(1, (room - mins) / max(pref - mins, 1)))
            return zip(ws, prefs).map { $0.minWidth + ($1 - $0.minWidth) * k }
        }
        func grows(_ w: HomeWidget) -> Bool { w.flexible && custom[w.rawValue] == nil }
        let flexPref = ws.filter(grows).reduce(0) { $0 + $1.preferredWidth }
        let extra = room - pref
        return zip(ws, prefs).map { w, p in grows(w) && flexPref > 0 ? p + extra * w.preferredWidth / flexPref : p }
    }

    /// Arrastar a borda direita do widget `i`: usa o espaço livre e depois empurra os vizinhos até o mínimo deles.
    static func resize(_ ws: [HomeWidget], _ start: [CGFloat], index i: Int, by d: CGFloat, in avail: CGFloat) -> [CGFloat] {
        var out = start
        let room = avail - spacing * CGFloat(ws.count - 1)
        out[i] = max(ws[i].minWidth, start[i] + d)
        var over = out.reduce(0, +) - room
        for j in Array((i + 1)..<ws.count) + Array((0..<i).reversed()) where over > 0 {
            let give = min(over, out[j] - ws[j].minWidth)
            out[j] -= give; over -= give
        }
        if over > 0 { out[i] -= over }
        return out
    }
}
