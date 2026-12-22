import SwiftUI

private func clock(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

/// Asa esquerda: um logo por agente rodando (até 3), lado a lado e sem sobrepor.
/// Duas sessões do mesmo agente mostram o logo uma vez, com o número de sessões.
struct AgentWingLeft: View {
    let sessions: [AgentSession]
    var body: some View {
        var seen = Set<String>()
        let kinds = sessions.map(\.kind).filter { seen.insert($0.rawValue).inserted }
        return HStack(spacing: 6) {
            ForEach(Array(kinds.prefix(3)), id: \.rawValue) { k in
                let n = sessions.filter { $0.kind == k }.count
                AgentLogo(kind: k, size: 16)
                    .overlay(alignment: .bottomTrailing) {
                        if n > 1 {
                            Text("\(n)").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 2.5).background(Capsule().fill(k.color))
                                .offset(x: 4, y: 3)
                        }
                    }
            }
        }
        .fixedSize()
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
            Text(L("terminou")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
            Text("· \(clock(finish.duration))").font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(.gray)
        }
        .lineLimit(1).fixedSize()
    }
}
