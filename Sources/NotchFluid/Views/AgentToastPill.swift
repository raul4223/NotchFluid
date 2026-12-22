import SwiftUI

/// Pílula de vidro escuro mostrada no topo do conteúdo quando um agente termina com o painel aberto.
struct AgentToastPill: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var monitor = AgentMonitor.shared
    @ObservedObject var prefs = Prefs.shared
    var body: some View {
        ZStack {
            if let f = monitor.finished, prefs.showAgents, vm.tab != .agents {
                HStack(spacing: 6) {
                    AgentLogo(kind: f.kind, size: 16)
                    Text(f.kind.displayName).font(.system(size: 12, weight: .semibold)).foregroundStyle(f.kind.color)
                    Text(L("terminou")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                    let s = Int(f.duration)
                    Text("· \(s / 60):\(String(format: "%02d", s % 60))").font(.system(size: 11).monospacedDigit()).foregroundStyle(.gray)
                }
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Capsule().fill(.black.opacity(0.82))).overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
                .transition(.blurReplace)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .animation(Anim.tab, value: monitor.finished)
    }
}
