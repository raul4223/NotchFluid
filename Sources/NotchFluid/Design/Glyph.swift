import SwiftUI

/// Ícones próprios do NotchFluid: traço único, pontas redondas, grade de 24×24.
/// Comandos: M/L/C/Z como no SVG (absolutos), O = círculo (cx cy r), E = elipse (cx cy rx ry), R = retângulo arredondado (x y w h r).
enum Glyph: String, CaseIterable {
    case look, home, music, calendar, alerts, lock, agents, general, privacy
    case notes, mirror, timer, system, batteries, downloads, awake
    case warning, check, plus

    fileprivate var data: String {
        switch self {
        case .look: "M 12 3.5 C 15.2 7.2 18 10.4 18 14 C 18 17.4 15.3 20 12 20 C 8.7 20 6 17.4 6 14 C 6 10.4 8.8 7.2 12 3.5 Z M 9 14.2 C 9 15.9 10.3 17.1 12 17.1"
        case .home: "R 3.5 5 7.5 14 3 R 14 5 6.5 5.5 2.2 R 14 13.5 6.5 5.5 2.2"
        case .music: "M 9 17 L 9 6.5 L 19 4.3 L 19 14.8"
        case .calendar: ""
        case .alerts: "M 5 17 C 6.3 15.6 6.5 14 6.5 11 C 6.5 7.6 8.9 5 12 5 C 15.1 5 17.5 7.6 17.5 11 C 17.5 14 17.7 15.6 19 17 Z M 10.3 20 C 11.2 20.8 12.8 20.8 13.7 20"
        case .lock: "R 3.5 4.5 17 11.5 2.6 M 2 19.5 L 22 19.5 M 10.5 10 L 10.5 8.9 C 10.5 6.9 13.5 6.9 13.5 8.9 L 13.5 10"
        // balão com os olhos do mascote
        case .agents: "M 9 17.5 L 9 20.5 L 12.5 17.5 L 15 17.5 C 18 17.5 20 15.5 20 12.5 L 20 10 C 20 7 18 5 15 5 L 9 5 C 6 5 4 7 4 10 L 4 12.5 C 4 15.5 6 17.5 9 17.5 Z M 9.5 10.3 L 9.5 12.2 M 14.5 10.3 L 14.5 12.2"
        case .general: "M 4 8 L 12.5 8 M 17.5 8 L 20 8 O 15 8 2.5 M 4 16 L 6.5 16 M 11.5 16 L 20 16 O 9 16 2.5"
        case .privacy: "M 12 3.5 L 18.5 6 L 18.5 11.5 C 18.5 15.8 16 18.8 12 20.5 C 8 18.8 5.5 15.8 5.5 11.5 L 5.5 6 Z M 9.2 11.8 L 11.3 13.9 L 14.9 9.9"
        case .notes: "R 5 4 14 16 3.5 M 9 9 L 15 9 M 9 12.5 L 15 12.5 M 9 16 L 12 16"
        case .mirror: "O 12 10 6.5 M 12 16.5 L 12 20.5 M 8.5 20.5 L 15.5 20.5 M 9.3 10 C 9.3 8.5 10.5 7.3 12 7.3"
        case .timer: "O 12 13 7 M 12 9.5 L 12 13 L 14.3 14.5 M 10 3.5 L 14 3.5"
        case .system: "M 5.5 17.5 C 4.5 16.2 4 14.7 4 13 C 4 8.6 7.6 5 12 5 C 16.4 5 20 8.6 20 13 C 20 14.7 19.5 16.2 18.5 17.5 M 12 13.5 L 15.5 9.5"
        case .batteries: "R 3.5 8 15 8.5 2.8 M 21 11 L 21 13.5 M 7 11 L 7 13.5 M 10.5 11 L 10.5 13.5"
        case .downloads: "M 12 4.5 L 12 14.5 M 8 10.8 L 12 14.8 L 16 10.8 M 5 19 L 19 19"
        case .awake: "M 5 9 L 17 9 L 17 14 C 17 17 15 19 12 19 L 10 19 C 7 19 5 17 5 14 Z M 17 10.5 C 19 10.5 20.5 11.3 20.5 12.8 C 20.5 14.5 19 15.3 17 15.3 M 9 3.5 L 9 6 M 13 3.5 L 13 6"
        case .warning: "M 12 4.5 L 20.5 19 L 3.5 19 Z M 12 10 L 12 14 M 12 16.4 L 12 16.5"
        case .check: "O 12 12 8 M 8.5 12.3 L 11 14.7 L 15.5 9.7"
        case .plus: "M 12 5 L 12 19 M 5 12 L 19 12"
        }
    }

    /// Partes cheias, por cima do traço.
    fileprivate var solid: String {
        switch self {
        case .music: "M 9 6.5 L 19 4.3 L 19 7.6 L 9 9.8 Z E 6.9 17.1 2.5 2.1 E 16.9 14.9 2.5 2.1"      // nota dupla, como a do Apple Music
        case .lock: "R 9.4 9.8 5.2 3.9 1"      // cadeado no meio da tela do Mac
        default: ""
        }
    }
    /// Desenhos que continuam sendo o símbolo do macOS.
    fileprivate var symbol: String? { self == .calendar ? "calendar" : nil }

    /// Traçado na grade de 24×24, montado uma vez só.
    fileprivate static let paths: [Glyph: Path] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, parse($0.data)) })
    fileprivate static let solids: [Glyph: Path] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, parse($0.solid)) })

    private static func parse(_ s: String) -> Path {
        var p = Path(), t = s.split(separator: " ")[...]
        func n() -> CGFloat { CGFloat(Double(t.removeFirst()) ?? 0) }
        func pt() -> CGPoint { let x = n(); return CGPoint(x: x, y: n()) }
        while let c = t.popFirst() {
            switch c {
            case "M": p.move(to: pt())
            case "L": p.addLine(to: pt())
            case "C": let a = pt(), b = pt(); p.addCurve(to: pt(), control1: a, control2: b)
            case "O": let c = pt(), r = n(); p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            case "E": let c = pt(), rx = n(), ry = n(); p.addEllipse(in: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2))
            case "R":
                let o = pt(), w = n(), h = n(), r = n()
                p.addRoundedRect(in: CGRect(x: o.x, y: o.y, width: w, height: h), cornerSize: CGSize(width: r, height: r), style: .continuous)
            case "Z": p.closeSubpath()
            default: assertionFailure("comando desconhecido em Glyph: \(c)")
            }
        }
        return p
    }
}

/// Desenha um `Glyph` na cor do texto (`foregroundStyle`). Só decoração: o nome fica no rótulo ao lado.
struct GlyphIcon: View {
    let glyph: Glyph
    var size: CGFloat = 18
    init(_ glyph: Glyph, size: CGFloat = 18) { self.glyph = glyph; self.size = size }

    private struct Trace: Shape {
        let source: Path?
        func path(in r: CGRect) -> Path { (source ?? Path()).applying(CGAffineTransform(scaleX: r.width / 24, y: r.height / 24)) }
    }
    var body: some View {
        ZStack {
            if let symbol = glyph.symbol {
                Image(systemName: symbol).font(.system(size: size * 0.86))
            } else {
                Trace(source: Glyph.paths[glyph]).stroke(style: StrokeStyle(lineWidth: size / 24 * 1.7, lineCap: .round, lineJoin: .round))
                Trace(source: Glyph.solids[glyph]).fill()
            }
        }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Ícone de módulo ou widget no notch: música e agentes usam o desenho próprio (o mesmo dos Ajustes); os outros, o símbolo do macOS.
struct NotchIcon: View {
    let name: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    init(_ name: String, size: CGFloat = 13, weight: Font.Weight = .regular) { self.name = name; self.size = size; self.weight = weight }
    var body: some View {
        switch name {
        case "music.note": GlyphIcon(.music, size: size * 1.3)
        case "sparkles": GlyphIcon(.agents, size: size * 1.3)
        default: Image(systemName: name).font(.system(size: size, weight: weight))
        }
    }
}
