import SwiftUI
import AppKit

/// Captura scroll (trackpad ou roda do mouse) e hover sobre uma área.
/// Direção normalizada: dedo/roda para CIMA = +1, independente da "rolagem natural" do sistema.
struct ScrollCatcher: NSViewRepresentable {
    var onScroll: (Int) -> Void
    var onHover: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> V { let v = V(); v.owner = self; return v }
    func updateNSView(_ v: V, context: Context) { v.owner = self }

    final class V: NSView {
        var owner: ScrollCatcher?
        private var acc: CGFloat = 0
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        override func mouseEntered(with event: NSEvent) { owner?.onHover(true) }
        override func mouseExited(with event: NSEvent) { owner?.onHover(false); acc = 0 }
        override func scrollWheel(with event: NSEvent) {
            // Inércia (o "deslize" que continua depois de soltar os dedos) não conta: só o movimento real.
            if event.momentumPhase != [] { acc = 0; return }
            let dy = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
            guard dy != 0 else { if event.phase == .ended || event.phase == .cancelled { acc = 0 }; return }
            if !event.hasPreciseScrollingDeltas {
                // roda do mouse: exatamente um passo por "clique", qualquer que seja a aceleração
                owner?.onScroll(dy > 0 ? 1 : -1)
                return
            }
            // trackpad: um passo a cada ~28 pt de deslize, para dar para ir de um em um
            if event.phase == .began { acc = 0 }
            if (acc > 0 && dy < 0) || (acc < 0 && dy > 0) { acc = 0 }   // mudou de direção: recomeça
            acc += dy
            let step: CGFloat = 28
            while abs(acc) >= step {
                owner?.onScroll(acc > 0 ? 1 : -1)
                acc -= acc > 0 ? step : -step
            }
            if event.phase == .ended || event.phase == .cancelled { acc = 0 }
        }
    }
}

/// Relógio: Timer e Cronômetro no mesmo lugar, no estilo do app Relógio da Apple.
/// `wide` = ocupa o notch aberto inteiro (aba Relógio); compacto = cartão do Recanto.
struct TimerWidget: View {
    var wide = false
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var cal = CalendarService.shared
    @AppStorage("clockMode") private var mode = "timer"
    @Namespace private var pill

    var body: some View {
        Group {
            if mode == "stopwatch" { StopwatchFace(wide: wide, header: header) }
            else { TimerFace(wide: wide, header: header) }
        }
        .padding(.horizontal, wide ? 22 : 12).padding(.vertical, wide ? 14 : 10)
        .onAppear { cal.requestIfNeeded() }
    }

    private var header: AnyView {
        AnyView(HStack(spacing: 8) {
            modeSwitch
            Spacer(minLength: 0)
            if let line = cal.nextLine {
                Text(line).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1).truncationMode(.tail)
            }
        })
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

/// HH:MM:SS em que cada casa responde ao scroll do seu jeito: em cima dos segundos soma segundos,
/// dos minutos soma minutos, das horas soma horas. O vai-um é natural (59 s + 1 s = 1 min).
private struct TimerDigits: View {
    @ObservedObject var t = TimerModel.shared
    @ObservedObject var prefs = Prefs.shared
    let size: CGFloat
    @LState private var hover: Int? = nil
    private static let demo = CommandLine.arguments.contains("--demo-clock")   // gravação: ignora o cursor

    var body: some View {
        HStack(spacing: 0) {
            cell(0, t.hours)
            colon
            cell(1, t.minutes)
            colon
            cell(2, t.seconds)
        }
        .font(.system(size: size, weight: .thin))
        .monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.5)
        .help("Role sobre as horas, os minutos ou os segundos para ajustar")
    }

    private var colon: some View {
        Text(":").foregroundStyle(.white.opacity(0.45)).padding(.bottom, size * 0.08)
    }

    private func cell(_ i: Int, _ v: Int) -> some View {
        let dim = i == 0 && t.hours == 0 && hover != 0
        return Text(String(format: "%02d", v))
            .contentTransition(.numericText())
            .foregroundStyle(hover == i ? ClockColors.orange : .white.opacity(dim ? 0.35 : 1))
            .padding(.horizontal, size * 0.04)
            .background(RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
                .fill(.white.opacity(hover == i ? 0.07 : 0)))
            .overlay(ScrollCatcher(
                onScroll: { d in
                    let dir = prefs.timerScrollInverted ? -d : d
                    withAnimation(Anim.tab) { t.adjust(component: i, by: dir) }
                },
                onHover: { h in guard !Self.demo else { return }; withAnimation(.easeOut(duration: 0.12)) { hover = h ? i : (hover == i ? nil : hover) } }))
    }
}

private struct TimerFace: View {
    let wide: Bool
    let header: AnyView
    @ObservedObject var t = TimerModel.shared

    var body: some View {
        if wide { wideBody } else { compactBody }
    }

    // cartão do Recanto
    private var compactBody: some View {
        VStack(spacing: 6) {
            header
            HStack(spacing: 4) {
                StepButton(label: "−1m") { withAnimation(Anim.tab) { t.add(-60) } }.disabled(t.remaining == 0)
                StepButton(label: "−1s", subtle: true) { withAnimation(Anim.tab) { t.add(-1) } }.disabled(t.remaining == 0)
                TimerDigits(size: 30).frame(maxWidth: .infinity).frame(height: 42)
                StepButton(label: "+1s", subtle: true) { withAnimation(Anim.tab) { t.add(1) } }
                StepButton(label: "+1m") { withAnimation(Anim.tab) { t.add(60) } }
            }
            progress
            HStack(spacing: 6) { presets }
            HStack { cancelButton; Spacer(); startButton }
        }
    }

    // aba Relógio: o notch inteiro
    private var wideBody: some View {
        HStack(alignment: .center, spacing: 28) {
            VStack(alignment: .leading, spacing: 10) {
                header
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    StepButton(label: "−1m", size: 34) { withAnimation(Anim.tab) { t.add(-60) } }.disabled(t.remaining == 0)
                    StepButton(label: "−1s", size: 30, subtle: true) { withAnimation(Anim.tab) { t.add(-1) } }.disabled(t.remaining == 0)
                    TimerDigits(size: 72).frame(maxWidth: .infinity)
                    StepButton(label: "+1s", size: 30, subtle: true) { withAnimation(Anim.tab) { t.add(1) } }
                    StepButton(label: "+1m", size: 34) { withAnimation(Anim.tab) { t.add(60) } }
                }
                Spacer(minLength: 0)
                progress
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 14) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    presets
                }
                Spacer(minLength: 0)
                HStack { cancelButton; Spacer(); startButton }
            }
            .frame(width: 210)
        }
    }

    @ViewBuilder private var presets: some View {
        preset("5 min", 300); preset("10 min", 600); preset("30 min", 1800); preset("1 h", 3600)
    }

    private var cancelButton: some View {
        ClockButton(title: "Cancelar", color: .white, enabled: t.remaining > 0 || t.total > 0, size: wide ? 60 : 50) {
            withAnimation(Anim.tab) { t.reset() }
        }
    }
    private var startButton: some View {
        ClockButton(title: t.isRunning ? "Pausar" : (t.total > 0 ? "Retomar" : "Iniciar"),
                    color: t.isRunning ? ClockColors.orange : ClockColors.green,
                    enabled: t.remaining > 0, size: wide ? 60 : 50) {
            Haptics.tap(); t.toggle()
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
                .font(.system(size: wide ? 12 : 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity).frame(height: wide ? 30 : 22)
                .background(Capsule().fill(.white.opacity(0.10)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}

// MARK: - Cronômetro

private struct StopwatchFace: View {
    let wide: Bool
    let header: AnyView
    @ObservedObject var s = StopwatchModel.shared

    var body: some View {
        if wide {
            HStack(alignment: .center, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    Spacer(minLength: 0)
                    clock(76)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 14) {
                    laps(max: 4).frame(height: 84, alignment: .top)
                    Spacer(minLength: 0)
                    buttons(60)
                }
                .frame(width: 210)
            }
        } else {
            VStack(spacing: 6) {
                header
                clock(34).frame(height: 42)
                laps(max: 2).frame(height: 34, alignment: .top)
                buttons(50)
            }
        }
    }

    private func clock(_ size: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: s.isRunning ? 1.0 / 30 : 3600)) { _ in
            Text(StopwatchModel.format(s.elapsed))
                .font(.system(size: size, weight: .thin))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
        }
    }

    private func buttons(_ size: CGFloat) -> some View {
        HStack {
            ClockButton(title: s.isRunning ? "Volta" : "Zerar", color: .white,
                        enabled: s.isRunning || s.hasTime, size: size) {
                withAnimation(Anim.tab) { s.isRunning ? s.lap() : s.reset() }
            }
            Spacer()
            ClockButton(title: s.isRunning ? "Parar" : "Iniciar",
                        color: s.isRunning ? ClockColors.red : ClockColors.green, enabled: true, size: size) {
                Haptics.tap(); s.toggle()
            }
        }
    }

    /// Voltas mais recentes (o espaço fica reservado para o layout não pular).
    private func laps(max n: Int) -> some View {
        VStack(spacing: 3) {
            ForEach(Array(s.laps.prefix(n).enumerated()), id: \.offset) { i, lap in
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
    var size: CGFloat = 50
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: size * 0.21, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 4)
                .foregroundStyle(color.opacity(enabled ? 1 : 0.35))
                .frame(width: size, height: size)
                .background(Circle().fill(color.opacity(enabled ? 0.22 : 0.08)))
                .overlay(Circle().strokeBorder(color.opacity(enabled ? 0.3 : 0.1), lineWidth: 1).padding(2))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!enabled)
    }
}

/// Ajuste fino ao lado dos números: por fora ±1 min, por dentro (mais discretos) ±1 s.
private struct StepButton: View {
    let label: String
    var size: CGFloat = 26
    var subtle = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: size * 0.34, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(.white.opacity(isEnabled ? (subtle ? 0.65 : 0.9) : 0.3))
                .frame(width: size, height: size)
                .background(Circle().fill(.white.opacity(subtle ? 0.06 : 0.11)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
    }
}
