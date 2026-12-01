import SwiftUI
import AppKit

/// Captura scroll/click/hover sobre um dígito.
struct DigitInteraction: NSViewRepresentable {
    var onScroll: (Int) -> Void
    var onClick: () -> Void
    var onHover: (Bool) -> Void

    func makeNSView(context: Context) -> V {
        let v = V(); v.owner = self; return v
    }
    func updateNSView(_ v: V, context: Context) { v.owner = self }

    final class V: NSView {
        var owner: DigitInteraction?
        private var acc: CGFloat = 0
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        override func mouseEntered(with event: NSEvent) { owner?.onHover(true) }
        override func mouseExited(with event: NSEvent) { owner?.onHover(false) }
        override func mouseDown(with event: NSEvent) { owner?.onClick() }
        override func scrollWheel(with event: NSEvent) {
            let step: CGFloat = event.hasPreciseScrollingDeltas ? 8 : 1
            acc += event.scrollingDeltaY
            while abs(acc) >= step {
                owner?.onScroll(acc > 0 ? 1 : -1)
                acc -= acc > 0 ? step : -step
            }
        }
    }
}

struct TimerWidget: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var t = TimerModel.shared
    @ObservedObject var cal = CalendarService.shared
    @LState private var hover: Int? = nil

    var body: some View {
        VStack(spacing: 6) {
            if let line = cal.nextLine {
                Text(line).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                VStack(spacing: 3) {
                    HStack(spacing: 2) {
                        digit(0, t.hours, "h")
                        Text(":").foregroundStyle(.white.opacity(0.4))
                        digit(1, t.minutes, "m")
                        Text(":").foregroundStyle(.white.opacity(0.4))
                        digit(2, t.seconds, "s")
                    }
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .bubble(Capsule())
                    HStack(spacing: 2) {
                        ghost((t.hours + 1) % 100, "h"); Text(" ").font(.system(size: 11))
                        ghost((t.minutes + 1) % 60, "m"); Text(" ").font(.system(size: 11))
                        ghost((t.seconds + 1) % 60, "s")
                    }
                }
                VStack(spacing: 5) {
                    smallButton("1m") { t.add(60) }
                    smallButton("5m") { t.add(300) }
                }
            }
            Spacer(minLength: 0)
            HStack {
                GlassCircleButton(systemName: t.isRunning ? "pause.fill" : "play.fill", size: 32,
                                  tint: Color.blue.opacity(0.6)) { Haptics.tap(); t.toggle() }
                Spacer()
                GlassCircleButton(systemName: "xmark", size: 24) { t.reset() }
            }
        }
        .padding(10)
        .onAppear { cal.requestIfNeeded() }
    }

    func digit(_ i: Int, _ v: Int, _ unit: String) -> some View {
        Text(String(format: "%02d%@", v, unit))
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(hover == i ? Color.nfBlue : .white)
            .animation(Anim.tab, value: v)
            .overlay(DigitInteraction(
                onScroll: { d in withAnimation(Anim.tab) { t.adjust(component: i, by: d) } },
                onClick: { withAnimation(Anim.tab) { t.adjust(component: i, by: 1) } },
                onHover: { h in withAnimation(Anim.tab) { hover = h ? i : (hover == i ? nil : hover) } }))
    }
    func ghost(_ v: Int, _ unit: String) -> some View {
        Text(String(format: "%02d%@", v, unit))
            .font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white.opacity(0.3))
            .frame(maxWidth: .infinity)
    }
    func smallButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .bubble(Circle(), interactive: true)
        }
        .buttonStyle(PressScaleStyle())
    }
}
