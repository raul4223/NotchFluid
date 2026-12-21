import SwiftUI

/// Paleta da "bolha" (referência: vidro escuro azul-marinho com borda ciano acesa).
enum Bubble {
    // vêm da paleta escolhida nos Ajustes (padrão "Oceano": azul-marinho com borda ciano)
    static var ink:  Color { Color(nsColor: NotchPalette.current.tint) }   // quase preto
    static var navy: Color { Color(nsColor: NotchPalette.current.deep) }
    static var glow: Color { Color(nsColor: NotchPalette.current.glow) }   // luz refratada
    static var rim:  Color { Color(nsColor: NotchPalette.current.rim) }    // borda acesa
}

/// Vidro escuro em forma de bolha para widgets e botões:
/// corpo escuro, luz azul acumulada embaixo (como uma lente) e borda nítida.
/// Sem `glassEffect` aqui (performance): o único vidro nativo é o do painel principal.
struct BubbleGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var interactive = false
    var glow = false
    @ObservedObject private var prefs = Prefs.shared

    @ViewBuilder func body(content: Content) -> some View {
        // cartões acompanham o fundo: sólido (0) … quase transparente (1)
        let k = 0.3 + 0.7 * pow(1 - prefs.transparency, 1.15)
        if prefs.glassStyle == .dynamic {
            // Vidro dinâmico: o fundo já faz o degradê, então os cartões são só um véu claro com contorno fino.
            content.background {
                ZStack {
                    // o véu escurece para baixo, onde o vidro clareia: o texto continua legível sobre janelas brancas
                    shape.fill(LinearGradient(colors: [.black.opacity(0.14), .black.opacity(glow ? 0.56 - 0.3 * prefs.transparency : 0.2)],
                                              startPoint: .top, endPoint: .bottom))
                    shape.fill(.white.opacity(0.075))
                    if let tint { shape.fill(tint) }
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                }
            }
        } else {
        content
            .background {
                ZStack {
                    shape.fill(LinearGradient(colors: [Bubble.ink.opacity(0.75 * k), Bubble.navy.opacity(0.6 * k)],
                                              startPoint: .top, endPoint: .bottom))
                    if let tint {
                        shape.fill(LinearGradient(colors: [tint.opacity(0.55 * k), tint.opacity(0.9 * k)],
                                                  startPoint: .top, endPoint: .bottom))
                    }
                    // lente: luz concentrada na base
                    shape.fill(LinearGradient(stops: [
                        .init(color: .clear, location: 0.45),
                        .init(color: Bubble.glow.opacity(0.18 * k), location: 1)
                    ], startPoint: .top, endPoint: .bottom))
                    .blendMode(.plusLighter)
                    if glow {
                        // brilho interno na borda inferior (só nos cartões grandes)
                        shape.strokeBorder(Bubble.rim.opacity(0.55), lineWidth: 4)
                            .blur(radius: 3)
                            .mask(LinearGradient(colors: [.clear, .white], startPoint: .center, endPoint: .bottom))
                            .clipShape(shape)
                            .drawingGroup()
                    }
                    // borda nítida
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.06), Bubble.rim.opacity(0.45)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
            }
        }
    }
}

extension View {
    func bubble<S: InsettableShape>(_ shape: S, tint: Color? = nil, interactive: Bool = false, glow: Bool = false) -> some View {
        modifier(BubbleGlass(shape: shape, tint: tint, interactive: interactive, glow: glow))
    }
}
