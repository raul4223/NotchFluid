import SwiftUI
import AppKit

struct HeaderBar: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var player = NowPlayingService.shared
    @Namespace private var ns

    var body: some View {
        // 3 colunas: esquerda | faixa do notch físico (nada entra aqui) | direita
        HStack(spacing: 0) {
          HStack(spacing: 8) {
            // grade de módulos (estilo Vorssaint)
            Button {
                Haptics.tap()
                withAnimation(Anim.tab) { vm.tab = vm.tab == .grid ? Prefs.shared.pinnedTab : .grid }
            } label: {
                Image(systemName: vm.tab == .grid ? "chevron.left" : "square.grid.2x2.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(vm.tab == .grid ? Color.nfBlue : .white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .bubble(Circle(), interactive: true)
                    .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle())
            .help(L("Módulos (⌥⌘ + letra abre direto)"))
            ZStack {
                // vidro (pílula) numa camada própria, atrás dos rótulos — senão o container embaça o texto
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 6) {
                        ForEach(headerTabs, id: \.self) { t in
                            tabLabel(t).hidden().background { pill(t) }
                        }
                    }
                }
                HStack(spacing: 6) {
                    ForEach(headerTabs, id: \.self) { t in tabButton(t) }
                }
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          Color.clear.frame(width: vm.notchSize.width + 24)    // área do notch físico, sempre livre
          HStack(spacing: 6) {
                if player.hasTrack {
                    HStack(spacing: 6) {
                        // capa sempre visível
                        Group {
                            if let art = player.artwork { Image(nsImage: art).resizable().scaledToFill() }
                            else if let ic = player.sourceIcon { Image(nsImage: ic).resizable().scaledToFit() }
                            else { Image(systemName: "music.note").foregroundStyle(.white.opacity(0.8)) }
                        }
                        .frame(width: player.isVideo ? 30 : 22, height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        // título e artista em carrossel quando não cabem
                        VStack(alignment: .leading, spacing: 1) {
                            Marquee(text: player.title, size: 11, weight: .semibold, color: .white.withAlphaComponent(0.9))
                            if !player.artist.isEmpty {
                                Marquee(text: player.artist, size: 9, weight: .regular, color: .gray)
                            }
                        }
                        .frame(minWidth: 30, maxWidth: .infinity, alignment: .leading)
                    }
                    .layoutPriority(-1)
                    .help("\(player.title) – \(player.artist)")
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.gray)
                        .frame(width: 22)
                        .help(L("Nada tocando"))
                }
                GlassCircleButton(systemName: "backward.fill") { player.send("previous") }
                GlassCircleButton(systemName: player.isPlaying ? "pause.fill" : "play.fill") { player.send("toggle") }
                GlassCircleButton(systemName: "forward.fill") { player.send("next") }
                GlassCircleButton(systemName: "gearshape.fill") { SettingsWindow.shared.show() }
          }
          .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: max(vm.notchSize.height - 6, 26))
    }

    @ViewBuilder func pill(_ t: NotchTab) -> some View {
        if vm.tab == t {
            Color.clear
                .glassEffect(.clear.tint(Color(red: 0.10, green: 0.22, blue: 0.55).opacity(0.75)).interactive(), in: Capsule())
                .glassEffectID("tabPill", in: ns)
        }
    }

    /// Recanto e Bandeja sempre; o módulo atual (se for outro) aparece como terceira aba.
    var headerTabs: [NotchTab] {
        var t: [NotchTab] = [.home, .tray]
        if let m = NotchModule(rawValue: vm.tab.rawValue), m != .home, m != .tray { t.append(m.tab) }
        return t
    }

    func tabLabel(_ t: NotchTab) -> some View {
        let m = NotchModule(rawValue: t.rawValue) ?? .home
        // aba selecionada mostra ícone + nome; as outras só o ícone (cabe ao lado do notch físico)
        return Group {
            if vm.tab == t { Label(m.title, systemImage: m.icon) }
            else { Image(systemName: m.icon).help(m.title) }
        }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(vm.tab == t ? Color.nfBlue : .white.opacity(0.7))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .lineLimit(1).fixedSize()
    }

    func tabButton(_ t: NotchTab) -> some View {
        Button {
            Haptics.tap()
            vm.select(t)
        } label: {
            tabLabel(t).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
