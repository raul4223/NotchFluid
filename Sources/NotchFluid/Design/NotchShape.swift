import SwiftUI

/// Forma da bolha: um "squircle" com os QUATRO cantos convexos (superelipse), encostado no topo da tela.
/// - Fechado: cantos de cima ~0 e de baixo pequenos → idêntico ao notch físico (fica escondido atrás dele).
/// - Aberto: cantos grandes em cima e embaixo; os de baixo se alongam na vertical quando a forma é alta,
///   então as laterais nunca ficam retas — parece uma gota/bolha de líquido de verdade.
struct NotchShape: Shape {
    var topRadius: CGFloat      // raio dos cantos superiores (convexos)
    var bottomRadius: CGFloat   // largura dos cantos inferiores

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    /// 2 = elipse; ~2.8 = curvatura contínua de bolha (sem "quina" onde a curva encontra a reta).
    private static let exponent: CGFloat = 2.8

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addLines(outline(in: r))
        p.closeSubpath()
        return p
    }

    /// Contorno como polilinha densa, sentido horário (y para baixo), começando no topo-esquerdo.
    /// Os pontos ficam a ~`spacing` pt um do outro (reamostrado por comprimento de arco), o que permite
    /// deslocar cada ponto pela normal (ondas do fluido) sem criar quinas.
    func outline(in r: CGRect, spacing: CGFloat = 0) -> [CGPoint] {
        let halfW = r.width / 2
        let tr = max(0, min(topRadius, halfW, r.height * 0.45))
        let stretch = max(0, min(1, (r.height - 40) / 160))
        let bw = max(0, min(bottomRadius, halfW))
        let bh = max(0, min(bw * (1 + 0.6 * stretch), r.height - tr))

        var pts: [CGPoint] = [CGPoint(x: r.minX + tr, y: r.minY)]
        pts.append(CGPoint(x: r.maxX - tr, y: r.minY))
        Self.corner(&pts, cx: r.maxX - tr, cy: r.minY + tr, rx: tr, ry: tr, from: -.pi / 2, to: 0)
        pts.append(CGPoint(x: r.maxX, y: r.maxY - bh))
        Self.corner(&pts, cx: r.maxX - bw, cy: r.maxY - bh, rx: bw, ry: bh, from: 0, to: .pi / 2)
        pts.append(CGPoint(x: r.minX + bw, y: r.maxY))
        Self.corner(&pts, cx: r.minX + bw, cy: r.maxY - bh, rx: bw, ry: bh, from: .pi / 2, to: .pi)
        pts.append(CGPoint(x: r.minX, y: r.minY + tr))
        Self.corner(&pts, cx: r.minX + tr, cy: r.minY + tr, rx: tr, ry: tr, from: .pi, to: 1.5 * .pi)
        return spacing > 0 ? Self.resample(pts, spacing: spacing) : pts
    }

    /// Quadrante de superelipse (y para baixo: π/2 aponta para a base, -π/2 para o topo).
    /// Amostragem densa nas pontas: perto dos eixos |cos|^e tem derivada infinita, e ângulos uniformes
    /// deixavam um segmento longo e reto onde o canto encontra a reta (quina visível).
    private static func corner(_ p: inout [CGPoint], cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat,
                               from a0: CGFloat, to a1: CGFloat) {
        guard rx > 0.01, ry > 0.01 else { p.append(CGPoint(x: cx + rx * cos(a1), y: cy + ry * sin(a1))); return }
        let steps = 72
        let e = 2 / exponent
        for i in 1...steps {
            let u = CGFloat(i) / CGFloat(steps)
            let a = a0 + (a1 - a0) * (u - sin(2 * .pi * u) / (2 * .pi))
            let c = cos(a), s = sin(a)
            p.append(CGPoint(x: cx + rx * (c < 0 ? -1 : 1) * pow(abs(c), e),
                             y: cy + ry * (s < 0 ? -1 : 1) * pow(abs(s), e)))
        }
    }

    /// Reamostra uma polilinha fechada em pontos equidistantes.
    private static func resample(_ pts: [CGPoint], spacing: CGFloat) -> [CGPoint] {
        guard pts.count > 2 else { return pts }
        var cum: [CGFloat] = [0]
        cum.reserveCapacity(pts.count + 1)
        for i in 0..<pts.count {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            cum.append(cum[i] + hypot(b.x - a.x, b.y - a.y))
        }
        let total = cum[pts.count]
        guard total > 1 else { return pts }
        let n = max(Int(total / spacing), 16)
        var out: [CGPoint] = []
        out.reserveCapacity(n)
        var j = 0
        for k in 0..<n {
            let s = total * CGFloat(k) / CGFloat(n)
            while j < pts.count - 1 && cum[j + 1] < s { j += 1 }
            let a = pts[j], b = pts[(j + 1) % pts.count]
            let seg = max(cum[j + 1] - cum[j], 1e-6)
            let t = (s - cum[j]) / seg
            out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return out
    }
}
