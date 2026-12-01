import SwiftUI

private func clock(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

/// Asa esquerda: logos (até 3, sobrepostos) do agente rodando.
struct AgentWingLeft: View {
    let sessions: [AgentSession]
    var body: some View {
        let shown = Array(sessions.prefix(3))
        ZStack(alignment: .leading) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, s in
                AgentLogo(kind: s.kind, size: 18).offset(x: CGFloat(i) * 10)
            }
        }
        .frame(width: 18 + CGFloat(max(shown.count - 1, 0)) * 10, height: 18, alignment: .leading)
    }
}

/// Asa direita: cronômetro do que começou primeiro (+N se houver mais de 3).
struct AgentWingRight: View {
    let sessions: [AgentSession]
    var body: some View {
        if let first = sessions.first {
            HStack(spacing: 4) {
                if sessions.count > 3 {
                    Text("+\(sessions.count - 3)").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 4).background(Capsule().fill(.white.opacity(0.18)))
                }
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let text = clock(ctx.date.timeIntervalSince(first.startedAt))
                    Text(text)
                        .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(first.kind.color)
                        .lineLimit(1).fixedSize()
                }
            }
        }
    }
}

/// Toast do notch fechado, dividido em torno do notch: logo + nome | "terminou · 2:14".
struct AgentToastLeft: View {
    let finish: AgentFinish
    var body: some View {
        HStack(spacing: 6) {
            AgentLogo(kind: finish.kind, size: 18)
            Text(finish.kind.displayName).font(.system(size: 12, weight: .semibold)).foregroundStyle(finish.kind.color)
                .lineLimit(1).fixedSize()
        }
    }
}
struct AgentToastRight: View {
    let finish: AgentFinish
    var body: some View {
        HStack(spacing: 4) {
            Text("terminou").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
            Text("· \(clock(finish.duration))").font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(.gray)
        }
        .lineLimit(1).fixedSize()
    }
}
