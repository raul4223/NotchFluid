import SwiftUI
import AppKit

/// Captura o scroll (trackpad ou roda do mouse) sobre uma área.
struct ScrollCatcher: NSViewRepresentable {
    var onScroll: (Int) -> Void

    func makeNSView(context: Context) -> V { let v = V(); v.onScroll = onScroll; return v }
    func updateNSView(_ v: V, context: Context) { v.onScroll = onScroll }

    final class V: NSView {
        var onScroll: ((Int) -> Void)?
        private var acc: CGFloat = 0
        override func scrollWheel(with event: NSEvent) {
            // trackpad: um passo a cada ~10 pt de deslize; roda do mouse: um passo por "clique"
            let step: CGFloat = event.hasPreciseScrollingDeltas ? 10 : 1
            acc += event.scrollingDeltaY
            while abs(acc) >= step {
                onScroll?(acc > 0 ? 1 : -1)
                acc -= acc > 0 ? step : -step
            }
            if event.phase == .ended || event.momentumPhase == .ended { acc = 0 }
        }
    }
}

/// Relógio: Timer e Cronômetro no mesmo cartão, no estilo do app Relógio da Apple.
struct TimerWidget: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var cal = CalendarService.shared
    @AppStorage("clockMode") private var mode = "timer"
    @Namespace private var pill

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                modeSwitch
                Spacer(minLength: 0)
                if let line = cal.nextLine {
                    Text(line).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            if mode == "stopwatch" { StopwatchFace() } else { TimerFace() }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .onAppear { cal.requestIfNeeded() }
    }

    private var modeSwitch: some View {
        HStack(spacing: 0) {
            seg("timer", "Timer")
            seg("stopwatch", "Cronômetro")
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.08)))
        .fixedSize()
    }

    private func seg(_ id: String, _ title: String) -> some View {
        let on = mode == id
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { mode = id }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(on ? .black : .white.opacity(0.7))
                .padding(.horizontal, 10).frame(height: 20)
                .background {
                    if on { Capsule().fill(.white.opacity(0.92)).matchedGeometryEffect(id: "pill", in: pill) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Timer

private struct TimerFace: View {
    @ObservedObject var t = TimerModel.shared

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                StepButton(symbol: "minus") { withAnimation(Anim.tab) { t.add(-60) } }
                    .disabled(t.remaining == 0)
                Text(TimerModel.format(t.remaining))
                    .font(.system(size: 38, weight: .thin))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity).frame(height: 42)
                    .overlay(ScrollCatcher { d in withAnimation(Anim.tab) { t.scroll(d) } })
                    .help("Role para ajustar: segundos, depois minutos, depois horas")
                StepButton(symbol: "plus") { withAnimation(Anim.tab) { t.add(60) } }
            }
            progress
            HStack(spacing: 6) {
                preset("5 min", 300); preset("10 min", 600); preset("30 min", 1800); preset("1 h", 3600)
            }
            HStack {
                ClockButton(title: "Cancelar", color: .white, enabled: t.remaining > 0 || t.total > 0) {
                    withAnimation(Anim.tab) { t.reset() }
                }
                Spacer()
                ClockButton(title: t.isRunning ? "Pausar" : (t.total > 0 ? "Retomar" : "Iniciar"),
                            color: t.isRunning ? ClockColors.orange : ClockColors.green,
                            enabled: t.remaining > 0) {
                    Haptics.tap(); t.toggle()
                }
            }
        }
    }

    /// Barra fina de progresso + horário de término (como o sininho do Relógio).
    private var progress: some View {
        HStack(spacing: 8) {
            GeometryReader { g in
                let frac = t.total > 0 ? CGFloat(t.remaining) / CGFloat(t.total) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.10))
                    Capsule().fill(ClockColors.orange).frame(width: g.size.width * frac)
                        .animation(.linear(duration: 0.25), value: frac)
                }
            }
            .frame(height: 3)
            if let end = t.endsAt {
                Label(end.formatted(date: .omitted, time: .shortened), systemImage: "bell.fill")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                    .labelStyle(.titleAndIcon).fixedSize()
            }
        }
        .frame(height: 10)
        .opacity(t.total > 0 ? 1 : 0)
    }

    private func preset(_ title: String, _ secs: Int) -> some View {
        Button { withAnimation(Anim.tab) { t.add(secs) } } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity).frame(height: 22)
                .background(Capsule().fill(.white.opacity(0.10)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}

// MARK: - Cronômetro

private struct StopwatchFace: View {
    @ObservedObject var s = StopwatchModel.shared

    var body: some View {
        VStack(spacing: 6) {
            TimelineView(.periodic(from: .now, by: s.isRunning ? 1.0 / 30 : 3600)) { _ in
                Text(StopwatchModel.format(s.elapsed))
                    .font(.system(size: 38, weight: .thin))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
            }
            laps
            HStack {
                ClockButton(title: s.isRunning ? "Volta" : "Zerar", color: .white,
                            enabled: s.isRunning || s.hasTime) {
                    withAnimation(Anim.tab) { s.isRunning ? s.lap() : s.reset() }
                }
                Spacer()
                ClockButton(title: s.isRunning ? "Parar" : "Iniciar",
                            color: s.isRunning ? ClockColors.red : ClockColors.green, enabled: true) {
                    Haptics.tap(); s.toggle()
                }
            }
        }
    }

    /// Duas voltas mais recentes (ou o espaço vazio, para o layout não pular).
    private var laps: some View {
        VStack(spacing: 3) {
            ForEach(Array(s.laps.prefix(2).enumerated()), id: \.offset) { i, lap in
                HStack {
                    Text("Volta \(s.laps.count - i)")
                    Spacer()
                    Text(StopwatchModel.format(lap)).monospacedDigit()
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(i == 0 ? 0.8 : 0.5))
                Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5)
            }
        }
        .frame(height: 34, alignment: .top)
    }
}

// MARK: - peças

enum ClockColors {
    static let green  = Color(red: 0.19, green: 0.82, blue: 0.35)   // Iniciar
    static let orange = Color(red: 1.00, green: 0.62, blue: 0.04)   // Pausar
    static let red    = Color(red: 1.00, green: 0.27, blue: 0.23)   // Parar
}

/// Botão redondo do Relógio: disco translúcido da cor, anel fino e o texto na cor.
private struct ClockButton: View {
    let title: String
    let color: Color
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 4)
                .foregroundStyle(color.opacity(enabled ? 1 : 0.35))
                .frame(width: 50, height: 50)
                .background(Circle().fill(color.opacity(enabled ? 0.22 : 0.08)))
                .overlay(Circle().strokeBorder(color.opacity(enabled ? 0.3 : 0.1), lineWidth: 1).padding(2))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!enabled)
    }
}

/// − / + ao lado dos números (±1 min).
private struct StepButton: View {
    let symbol: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(isEnabled ? 0.85 : 0.3))
                .frame(width: 24, height: 24)
                .background(Circle().fill(.white.opacity(0.10)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
    }
}
