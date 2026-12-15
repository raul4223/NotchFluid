import SwiftUI

/// Widgets que podem morar no Recanto. A ordem e a seleção ficam em `Prefs.homeWidgets`.
enum HomeWidget: String, CaseIterable, Identifiable {
    case notes, mirror, timer, media, agents, calendar
    var id: String { rawValue }

    static let defaults: [HomeWidget] = [.notes, .mirror, .timer]

    var title: String {
        switch self {
        case .notes: "Notas"
        case .mirror: "Espelho"
        case .timer: "Relógio"
        case .media: "Mídia"
        case .agents: "Agentes"
        case .calendar: "Calendário"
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

    /// Larguras de cada widget: parte da preferida; se não couber, encolhe até a mínima;
    /// se sobrar espaço, os flexíveis crescem proporcionalmente.
    static func widths(_ ws: [HomeWidget], in avail: CGFloat) -> [CGFloat] {
        guard !ws.isEmpty else { return [] }
        let room = avail - spacing * CGFloat(ws.count - 1)
        let pref = ws.reduce(0) { $0 + $1.preferredWidth }
        let mins = ws.reduce(0) { $0 + $1.minWidth }
        if pref > room {
            let k = max(0, min(1, (room - mins) / max(pref - mins, 1)))
            return ws.map { $0.minWidth + ($0.preferredWidth - $0.minWidth) * k }
        }
        let flexPref = ws.filter(\.flexible).reduce(0) { $0 + $1.preferredWidth }
        let extra = room - pref
        return ws.map { w in
            guard w.flexible, flexPref > 0 else { return w.preferredWidth }
            return w.preferredWidth + extra * w.preferredWidth / flexPref
        }
    }
}
