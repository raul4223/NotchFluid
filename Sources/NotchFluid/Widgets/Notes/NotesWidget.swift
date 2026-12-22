import SwiftUI

struct NotesWidget: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var c = NotesController.shared

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                RichTextEditor(controller: c) { vm.notesFocused = $0 }
                if c.isEmpty {
                    Text(L("Escreva algo…"))
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.35))
                        .padding(.leading, 9).padding(.top, 6)
                        .allowsHitTesting(false)
                }
                HStack(spacing: 5) {
                    fmt("A", color: Color(NotesController.palette[0])) { c.cycleColor() }
                    fmt("B", weight: .bold) { c.toggleTrait(.boldFontMask) }
                    fmt("I", italic: true) { c.toggleTrait(.italicFontMask) }
                    fmt("U", underline: true) { c.toggleUnderline() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(8)
            }
            VStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { i in
                    let on = c.page == i
                    Button {
                        Haptics.tap()
                        withAnimation(Anim.tab) { c.switchPage(i) }
                    } label: {
                        Circle()
                            .fill(NotesController.pageColors[i].opacity(on ? 0.95 : 0.25))
                            .overlay(Text("\(i + 1)").font(.system(size: 11, weight: .bold))
                                .foregroundStyle(on ? .black.opacity(0.75) : .white.opacity(0.8)))
                            .frame(width: 26, height: 26)
                            .bubble(Circle(), interactive: true)
                            .scaleEffect(on ? 1.08 : 1)
                    }
                    .buttonStyle(PressScaleStyle())
                }
            }
            .padding(.horizontal, 8)
            .frame(maxHeight: .infinity)
        }
        .onDisappear { vm.notesFocused = false; c.flush() }
    }

    func fmt(_ t: String, color: Color = .white, weight: Font.Weight = .semibold, italic: Bool = false,
             underline: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t)
                .font(.system(size: 12, weight: weight))
                .italic(italic).underline(underline)
                .foregroundStyle(color)
                .frame(width: 24, height: 24)
                .bubble(Capsule(), interactive: true)
        }
        .buttonStyle(PressScaleStyle())
    }
}
