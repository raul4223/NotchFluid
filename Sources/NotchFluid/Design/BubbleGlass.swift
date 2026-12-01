import SwiftUI

/// Paleta da "bolha" (referência: vidro escuro azul-marinho com borda ciano acesa).
enum Bubble {
    static let ink    = Color(red: 0.015, green: 0.025, blue: 0.07)   // quase preto azulado
    static let navy   = Color(red: 0.04, green: 0.09, blue: 0.26)
    static let glow   = Color(red: 0.32, green: 0.58, blue: 1.0)      // luz azul refratada
    static let rim    = Color(red: 0.55, green: 0.86, blue: 1.0)      // borda ciano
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

    func body(content: Content) -> some View {
        let k = 1 - 0.5 * prefs.transparency
        content
            .background {
                ZStack {
                    shape.fill(LinearGradient(colors: [Bubble.ink.opacity(0.92 * k), Bubble.navy.opacity(0.85 * k)],
                                              startPoint: .top, endPoint: .bottom))
                    if let tint {
                        shape.fill(LinearGradient(colors: [tint.opacity(0.55 * k), tint.opacity(0.9 * k)],
                                                  startPoint: .top, endPoint: .bottom))
                    }
                    // lente: luz concentrada na base
                    shape.fill(LinearGradient(stops: [
                        .init(color: .clear, location: 0.45),
                        .init(color: Bubble.glow.opacity(0.42 * k), location: 1)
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
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.10), Bubble.rim.opacity(0.75)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
            }
    }
}

extension View {
    func bubble<S: InsettableShape>(_ shape: S, tint: Color? = nil, interactive: Bool = false, glow: Bool = false) -> some View {
        modifier(BubbleGlass(shape: shape, tint: tint, interactive: interactive, glow: glow))
    }
}
