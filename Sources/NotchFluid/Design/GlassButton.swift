import SwiftUI

/// Escala elástica ao pressionar (com spring).
struct PressScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.9
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(Anim.peek, value: configuration.isPressed)
    }
}

/// Botão circular de vidro.
struct GlassCircleButton: View {
    let systemName: String
    var size: CGFloat = 26
    var tint: Color? = nil
    var iconColor: Color = .white
    var iconSize: CGFloat? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize ?? size * 0.42, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: size, height: size)
                .bubble(Circle(), tint: tint, interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
    }
}

/// Botão em cápsula de vidro com texto.
struct GlassCapsuleButton<Label: View>: View {
    var tint: Color? = nil
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    var body: some View {
        Button(action: action) {
            label()
                .bubble(Capsule(), tint: tint, interactive: true)
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}
