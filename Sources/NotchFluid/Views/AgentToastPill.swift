import SwiftUI

/// Pílula de vidro escuro mostrada no topo do conteúdo quando um agente termina com o painel aberto.
struct AgentToastPill: View {
    @ObservedObject var monitor = AgentMonitor.shared
    @ObservedObject var prefs = Prefs.shared
    var body: some View {
        ZStack {
            if let f = monitor.finished, prefs.showAgents {
                HStack(spacing: 6) {
                    AgentLogo(kind: f.kind, size: 16)
                    Text(f.kind.displayName).font(.system(size: 12, weight: .semibold)).foregroundStyle(f.kind.color)
                    Text("terminou").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                    let s = Int(f.duration)
                    Text("· \(s / 60):\(String(format: "%02d", s % 60))").font(.system(size: 11).monospacedDigit()).foregroundStyle(.gray)
                }
                .padding(.horizontal, 12).padding(.vertical, 5)
                .bubble(Capsule())
                .transition(.blurReplace)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .animation(Anim.tab, value: monitor.finished)
    }
}
