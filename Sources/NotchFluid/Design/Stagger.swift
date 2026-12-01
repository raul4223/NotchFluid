import SwiftUI

/// Entrada escalonada: o conteúdo "chega" depois da forma, cada item com um pequeno atraso.
struct StaggerIn: ViewModifier {
    let index: Int
    @LState private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown ? 0 : 8)
            .scaleEffect(shown ? 1 : 0.92, anchor: .top)
            .onAppear {
                withAnimation(Anim.content.delay(0.04 * Double(index))) { shown = true }
            }
    }
}
extension View {
    func staggerIn(_ index: Int) -> some View { modifier(StaggerIn(index: index)) }
}

/// Cartão quase invisível — o vidro é o protagonista.
struct WidgetCard: ViewModifier {
    var glow = false
    func body(content: Content) -> some View {
        content
            .bubble(RoundedRectangle(cornerRadius: 20, style: .continuous), glow: glow)
    }
}
extension View { func widgetCard(glow: Bool = false) -> some View { modifier(WidgetCard(glow: glow)) } }

extension Color {
    static let nfBlue = Color(red: 0.35, green: 0.65, blue: 1)
}
