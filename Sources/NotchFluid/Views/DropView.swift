import SwiftUI

struct DropView: View {
    @EnvironmentObject var vm: NotchViewModel
    @LState private var trayTargeted = false
    @LState private var airTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: vm.notchSize.height - 6)
            // Sem GlassEffectContainer: ele elevava o vidro por cima dos ícones/rótulos (zonas vazias)
            HStack(spacing: 14) {
                    zone(icon: "tray.and.arrow.down.fill", label: L("Bandeja"), color: Color.nfBlue, targeted: trayTargeted)
                        .onDrop(of: [.fileURL], isTargeted: $trayTargeted) { providers in
                            loadFileURLs(from: providers) { urls in
                                TrayStore.shared.add(urls)
                                vm.isPinned = false
                                withAnimation(Anim.tab) { vm.tab = .tray }
                            }
                            return true
                        }
                    zone(icon: "airdrop", label: "AirDrop", color: .cyan, targeted: airTargeted)
                        .onDrop(of: [.fileURL], isTargeted: $airTargeted) { providers in
                            loadFileURLs(from: providers) { urls in
                                airDrop(urls)
                                vm.isPinned = false
                                vm.close()
                            }
                            return true
                        }
            }
            .padding(.vertical, 10)
            .padding(.bottom, 6)
        }
    }

    static let airDropIcon: NSImage? = {
        let path = "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app"
        if FileManager.default.fileExists(atPath: path) { return NSWorkspace.shared.icon(forFile: path) }
        return NSSharingService(named: .sendViaAirDrop)?.image
    }()

    func zone(icon: String, label: String, color: Color, targeted: Bool) -> some View {
        VStack(spacing: 8) {
            if icon == "airdrop", let img = Self.airDropIcon {
                Image(nsImage: img).resizable().scaledToFit().frame(width: 44, height: 44)
            } else {
                Image(systemName: icon == "airdrop" ? "dot.radiowaves.left.and.right" : icon)
                    .font(.system(size: 30, weight: .medium)).frame(height: 44)
            }
            Text(label).font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .bubble(RoundedRectangle(cornerRadius: 22, style: .continuous), tint: color.opacity(targeted ? 0.55 : 0.18), interactive: true, glow: true)
        .shadow(color: color.opacity(targeted ? 0.7 : 0), radius: 14)
        .scaleEffect(targeted ? 1.06 : 1)
        .animation(Anim.peek, value: targeted)
    }
}
