import SwiftUI

/// Borda viva da bolha: linha nítida ciano/branca + brilho interno (espessura do vidro),
/// apagada no topo (onde funde com o notch) e cada vez mais acesa até a base.
struct RimLight: View {
    let shape: NotchShape
    let notchHeight: CGFloat
    var pulse: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            // a borda acende já nos cantos de cima (bolha fechada), mais forte na base
            let start = min(0.5, 8 / max(geo.size.height, 1))
            let fade = LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .clear, location: start),
                .init(color: .white.opacity(0.6), location: min(0.9, start + 0.22)),
                .init(color: .white, location: 1)
            ], startPoint: .top, endPoint: .bottom)
            // gradiente estático (sem TimelineView: nada de redesenho contínuo)
            let tint = AngularGradient(colors: [Bubble.rim, Color(red: 0.45, green: 0.62, blue: 1),
                                                Color(red: 0.75, green: 0.7, blue: 1), Bubble.rim],
                                       center: .center, angle: .degrees(200))
            ZStack {
                // espessura: brilho interno largo e desfocado
                shape.stroke(tint, lineWidth: 14).blur(radius: 9).opacity(0.75)
                // segunda camada interna mais fina (lente)
                shape.stroke(Bubble.rim, lineWidth: 4).blur(radius: 2.5).opacity(0.55)
                // linha nítida
                shape.stroke(LinearGradient(colors: [Bubble.rim, .white], startPoint: .top, endPoint: .bottom),
                             lineWidth: 1.6)
            }
            .mask(fade)
            .clipShape(shape)
            .opacity(0.9 + 0.1 * pulse)
            .brightness(Double(pulse) * 0.4)
        }
        .allowsHitTesting(false)
    }
}

struct LiquidGlassBackground: View {
    let shape: NotchShape
    let isOpen: Bool
    let notchHeight: CGFloat
    var pulse: CGFloat = 0
    var parallax: CGSize = .zero
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        GeometryReader { geo in
            let h = max(geo.size.height, 1), w = geo.size.width
            let notchStop = min(0.9, (notchHeight + 6) / h)
            let t = prefs.transparency
            let k = 1 - 0.65 * t          // só ink/navy; o preto do topo fica sempre opaco
            ZStack {
                // 1. vidro nativo (refração do que está atrás), já escurecido — o único glassEffect do painel
                Color.clear
                    .glassEffect(.clear.tint(Bubble.ink.opacity(0.75 - 0.5 * t)), in: shape)
                    .opacity(isOpen ? 1 : 0)

                // grupo decorativo achatado numa textura só (drawingGroup); o vidro fica FORA
                ZStack {
                // 2. corpo da bolha: preto no topo (funde com o notch) → azul-marinho → base mais translúcida
                shape.fill(LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: notchStop),
                    .init(color: isOpen ? Bubble.ink.opacity(0.92 * k) : .black, location: min(0.95, notchStop + 0.2)),
                    .init(color: isOpen ? Bubble.navy.opacity(0.78 * k) : .black, location: 0.78),
                    .init(color: isOpen ? Bubble.navy.opacity(0.45 * k) : .black, location: 1)
                ], startPoint: .top, endPoint: .bottom))

                if isOpen {
                    // 3. lente: luz azul acumulada na base (como a refração das referências)
                    Ellipse()
                        .fill(Bubble.glow.opacity(0.55 + 0.25 * pulse))
                        .frame(width: w * 0.75, height: min(90, h * 0.35))
                        .blur(radius: 30)
                        .position(x: w / 2 + parallax.width, y: h + 6)
                        .blendMode(.plusLighter)
                        .transition(.opacity)
                    // núcleo claro da lente (ponto mais brilhante no centro da base)
                    Ellipse()
                        .fill(Color(red: 0.85, green: 0.88, blue: 1).opacity(0.35 + 0.2 * pulse))
                        .frame(width: w * 0.28, height: 26)
                        .blur(radius: 16)
                        .position(x: w / 2 + parallax.width * 1.5, y: h - 2)
                        .blendMode(.plusLighter)
                        .transition(.opacity)

                    // 4. borda acesa da bolha
                    RimLight(shape: shape, notchHeight: notchHeight, pulse: pulse).transition(.opacity)

                    // 5. reflexo especular discreto acompanhando o cursor
                    Capsule().fill(.white.opacity(0.07))
                        .frame(width: w * 0.3, height: 18)
                        .blur(radius: 16)
                        .position(x: w * 0.3 + parallax.width, y: h * 0.55 + parallax.height)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
                }
                .drawingGroup()
            }
            .clipShape(shape)
            // halo externo: a bolha "acende" o que está ao redor da base
            .background {
                if isOpen {
                    shape.stroke(Bubble.rim.opacity(0.45), lineWidth: 2)
                        .blur(radius: 8)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.5), location: 0.3),
                                                   .init(color: .white, location: 1)], startPoint: .top, endPoint: .bottom))
                        .transition(.opacity)
                }
            }
        }
    }
}
