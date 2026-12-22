import SwiftUI

struct ClosedNotchView: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var timer = TimerModel.shared
    @ObservedObject var stopwatch = StopwatchModel.shared
    @ObservedObject var player = NowPlayingService.shared
    @ObservedObject var calendar = CalendarService.shared
    @ObservedObject var agents = AgentMonitor.shared
    @ObservedObject var awake = AwakeModel.shared

    // prioridade: toast de agente > agente rodando > mídia > timer > calendário
    enum Mode { case agentToast, agent, media, timer, calendar, awake, none }
    var mode: Mode {
        if vm.agentToast, agents.finished != nil { return .agentToast }
        let agentOK = vm.agentRunning && !agents.running.isEmpty
        if agentOK && vm.mediaVisible { return vm.wingChoice == .media ? .media : .agent }   // escolhido no hover
        if agentOK { return .agent }
        if vm.mediaVisible { return .media }
        if Settings.liveActivities {
            if timer.isRunning || stopwatch.isRunning { return .timer }
            if calendar.minutesUntil != nil { return .calendar }
            if awake.isOn { return .awake }
        }
        return .none
    }

    private var asking: Bool { if case .ask? = vm.alert { return true }; return false }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                left.frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: vm.notchSize.width - 16)       // centro: notch físico, vazio
                right.frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .frame(height: vm.notchSize.height)
            .opacity(vm.hasLiveActivity && vm.state != .open && !vm.wingsTucked && !asking ? 1 : 0)
            if let a = vm.alert {
                AlertContent(alert: a).padding(.top, a.isLevel ? -4 : 0)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
            } else if vm.chooserVisible {
                WingChooser()
                    .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .top)))
            }
        }
        .animation(Anim.peek, value: vm.chooserVisible)
    }

    @ViewBuilder var left: some View {
        switch mode {
        case .agentToast:
            if let f = agents.finished { AgentToastLeft(finish: f) }
        case .agent:
            AgentWingLeft(sessions: agents.running)
        case .media:
            let video = player.isVideo
            Group {
                if let art = player.artwork {
                    Image(nsImage: art).resizable().scaledToFill()
                } else if let ic = player.sourceIcon {
                    Image(nsImage: ic).resizable().scaledToFit()
                } else {
                    Image(systemName: "music.note").foregroundStyle(.white.opacity(0.8)).background(Color.white.opacity(0.1))
                }
            }
            .frame(width: video ? 30 : 20, height: 20)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        case .calendar:
            Image(systemName: "calendar").font(.system(size: 12, weight: .semibold)).foregroundStyle(.red)
        case .timer:
            Image(systemName: timer.isRunning ? "timer" : "stopwatch")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(timer.isRunning ? ClockColors.orange : ClockColors.green)
        case .awake:
            Image(systemName: "cup.and.saucer.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(ClockColors.orange)
        case .none: EmptyView()
        }
    }

    @ViewBuilder var right: some View {
        switch mode {
        case .agentToast:
            if let f = agents.finished { AgentToastRight(finish: f) }
        case .agent:
            AgentWingRight(sessions: agents.running)
        case .media:
            AudioBars(color: player.artworkColor)
        case .timer:
            if timer.isRunning {
                Text(TimerModel.format(timer.remaining))
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.white)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(StopwatchModel.format(stopwatch.elapsed, centis: false))
                        .font(.system(size: 12, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.white)
                }
            }
        case .calendar:
            Text(L("em \(calendar.minutesUntil ?? 0) min"))
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                .lineLimit(1).fixedSize()
        case .awake:
            TimelineView(.periodic(from: .now, by: 1)) { c in
                Text(awake.label(at: c.date)).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.white)
            }
        case .none: EmptyView()
        }
    }
}

/// Barras de áudio. Com som de verdade chegando (AudioSpectrum), cada barra segue uma faixa de frequência
/// (grave → agudo) a 30 fps; sem sinal/permissão, cai na animação genérica. Tudo em Core Animation.
struct AudioBars: NSViewRepresentable {
    var color = Color(red: 1, green: 0.35, blue: 0.3)
    func makeNSView(context: Context) -> AudioBarsView { AudioBarsView() }
    func updateNSView(_ v: AudioBarsView, context: Context) { v.setColor(NSColor(color).cgColor) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AudioBarsView, context: Context) -> CGSize? {
        CGSize(width: 20, height: 16)
    }
}

final class AudioBarsView: NSView {
    private var bars: [CALayer] = []
    private var link: CADisplayLink?
    private var live = false
    private var acquired = false

    override init(frame: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 20, height: 16))
        wantsLayer = true
        for i in 0..<4 {
            let bar = CALayer()
            bar.bounds = CGRect(x: 0, y: 0, width: 3, height: 16)
            bar.cornerRadius = 1.5
            bar.position = CGPoint(x: CGFloat(i) * 5.5 + 1.5, y: 8)
            layer?.addSublayer(bar)
            bars.append(bar)
        }
        startGeneric()
    }
    required init?(coder: NSCoder) { fatalError() }

    func setColor(_ c: CGColor) { bars.forEach { $0.backgroundColor = c } }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            if !acquired { AudioSpectrum.shared.acquire(); acquired = true }
            if link == nil {
                let l = displayLink(target: self, selector: #selector(tick))
                l.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
                l.add(to: .main, forMode: .common)
                link = l
            }
        } else {
            link?.invalidate(); link = nil
            if acquired { AudioSpectrum.shared.release(); acquired = false }
        }
    }

    @objc private func tick() {
        let (lv, signal) = AudioSpectrum.shared.read()
        if signal != live {
            live = signal
            if live { bars.forEach { $0.removeAnimation(forKey: "bounce") } } else { startGeneric() }
        }
        guard live else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, b) in bars.enumerated() {
            let v = CGFloat(max(0.18, min(1, lv[i])))
            b.transform = CATransform3DMakeScale(1, v, 1)
        }
        CATransaction.commit()
    }

    private func startGeneric() {
        let durations: [CFTimeInterval] = [0.42, 0.55, 0.37, 0.48]
        for (i, bar) in bars.enumerated() {
            bar.transform = CATransform3DIdentity
            let anim = CABasicAnimation(keyPath: "transform.scale.y")
            anim.fromValue = 0.25; anim.toValue = 1.0
            anim.duration = durations[i]; anim.autoreverses = true; anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            anim.timeOffset = Double(i) * 0.13
            bar.add(anim, forKey: "bounce")
        }
    }
}

/// Agente rodando + mídia tocando: dois bloquinhos no hover para escolher o que fica nas asas.
struct WingChooser: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var agents = AgentMonitor.shared
    @ObservedObject var player = NowPlayingService.shared

    var body: some View {
        HStack(spacing: 8) {
            block(.agent) {
                if let s = agents.running.first {
                    AgentLogo(kind: s.kind, size: 16)
                    Text(s.kind.displayName).font(.system(size: 11, weight: .semibold)).foregroundStyle(s.kind.color)
                }
            }
            block(.media) {
                Group {
                    if let art = player.artwork { Image(nsImage: art).resizable().scaledToFill() }
                    else if let ic = player.sourceIcon { Image(nsImage: ic).resizable().scaledToFit() }
                    else { Image(systemName: "music.note").foregroundStyle(.white) }
                }
                .frame(width: 22, height: 16).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                Text(player.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1).frame(maxWidth: 96, alignment: .leading)
            }
        }
        .padding(.horizontal, 10)
    }

    func block<C: View>(_ choice: WingChoice, @ViewBuilder _ c: () -> C) -> some View {
        let on = vm.wingChoice == choice
        return Button {
            Haptics.tap()
            withAnimation(Anim.peek) { vm.wingChoice = choice }
        } label: {
            HStack(spacing: 6) { c() }
                .padding(.horizontal, 10).frame(height: 32).frame(maxWidth: .infinity)
                .bubble(RoundedRectangle(cornerRadius: 11, style: .continuous), tint: on ? Color.nfBlue.opacity(0.5) : nil)
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(.white.opacity(on ? 0.5 : 0), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(PressScaleStyle(scale: 0.93))
    }
}
