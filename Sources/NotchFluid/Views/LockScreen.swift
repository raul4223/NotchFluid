import SwiftUI
import AppKit

/// Cartões na tela bloqueada: música tocando, timer, cronômetro e "ficar acordado".
/// A janela vai para um espaço do SkyLight acima da tela de bloqueio (não há API pública); se as funções
/// não existirem nesta versão do macOS, o recurso simplesmente não aparece.
final class LockScreen {
    static let shared = LockScreen()
    private var window: NSWindow?
    private var space: Int32 = 0

    private typealias CID = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Level = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32
    private static let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private static func fn<T>(_ n: String, _ t: T.Type) -> T? { dlsym(sky, n).map { unsafeBitCast($0, to: T.self) } }

    func start() {
        let c = DistributedNotificationCenter.default()
        c.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.show(locked: true) }
        c.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.hide() }
    }

    /// `locked: false` = prévia numa janela normal (Ajustes).
    func show(locked: Bool) {
        guard !locked || Prefs.shared.lockScreen else { return }
        hide()
        let s = NotchGeometry.current().screen.frame, size = NSSize(width: 380, height: 330)
        let w = NSPanel(contentRect: NSRect(x: s.midX - size.width / 2, y: s.minY + s.height * 0.2, width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false; w.isReleasedWhenClosed = false
        w.level = .init(rawValue: Int(CGShieldingWindowLevel()))
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        w.contentView = NSHostingView(rootView: LockCards(preview: !locked))
        w.orderFrontRegardless()
        if locked {
            guard let cid = Self.fn("SLSMainConnectionID", CID.self)?(), let create = Self.fn("SLSSpaceCreate", Create.self),
                  let level = Self.fn("SLSSpaceSetAbsoluteLevel", Level.self), let show = Self.fn("SLSShowSpaces", Show.self),
                  let add = Self.fn("SLSSpaceAddWindowsAndRemoveFromSpaces", Add.self) else { w.orderOut(nil); return }
            if space == 0 { space = create(cid, 1, 0); _ = level(cid, space, 400) }
            _ = show(cid, [NSNumber(value: space)] as CFArray)
            _ = add(cid, space, [NSNumber(value: w.windowNumber)] as CFArray, 7)
        }
        window = w
    }
    func hide() { window?.orderOut(nil); window?.contentView = nil; window = nil }
}

private struct LockCards: View {
    let preview: Bool
    @ObservedObject private var p = NowPlayingService.shared
    @ObservedObject private var t = TimerModel.shared
    @ObservedObject private var sw = StopwatchModel.shared
    @ObservedObject private var aw = AwakeModel.shared
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            if prefs.lockMusic && p.hasTrack { music }
            if prefs.lockTimers {
                if t.isRunning || t.total > 0 {
                    row("Timer", { TimerModel.format(t.remaining) }) {
                        round(t.isRunning ? "pause.fill" : "play.fill", t.isRunning ? L("Pausar") : L("Retomar"), ClockColors.orange) { t.toggle() }
                        round("xmark", L("Cancelar"), .white) { t.reset() }
                    }
                }
                if sw.isRunning { row(L("Cronômetro"), { StopwatchModel.format(sw.elapsed, centis: false) }) { round("pause.fill", L("Parar"), ClockColors.orange) { sw.pause() } } }
                if aw.isOn { row(L("Acordado"), { aw.label() }) { round("xmark", L("Desligar"), .white) { aw.stop() } } }
            }
            if preview && !p.hasTrack && !t.isRunning && !sw.isRunning && !aw.isOn {
                Text(L("Quando houver música ou timer, os cartões aparecem aqui.")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.8)).multilineTextAlignment(.center).padding(18).background(back)
            }
        }
        .padding(10).environment(\.colorScheme, .dark)
        .animation(Anim.tab, value: p.hasTrack)
    }
    private var back: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous).fill(LinearGradient(colors: [.black.opacity(0.92), .black.opacity(0.62)], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.13), lineWidth: 0.8))
    }
    private var music: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ArtworkView().frame(width: 52, height: 52).background(.white.opacity(0.07)).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Marquee(text: p.title, size: 15, weight: .semibold, color: .white)
                    Marquee(text: p.artist, size: 12, weight: .regular, color: .white.withAlphaComponent(0.6))
                }
                Spacer(minLength: 4)
                if p.isPlaying { AudioBars(color: p.artworkColor) }
            }
            SeekBar()
            HStack(spacing: 34) {
                control("backward.fill", 20, L("Anterior"), "previous")
                control(p.isPlaying ? "pause.fill" : "play.fill", 28, p.isPlaying ? L("Pausar") : L("Tocar"), "toggle").frame(width: 34)
                control("forward.fill", 20, L("Próxima"), "next")
            }
        }
        .padding(16).background(back)
    }
    private func control(_ i: String, _ s: CGFloat, _ h: String, _ cmd: String) -> some View {
        Button { p.send(cmd) } label: { Image(systemName: i).font(.system(size: s)).foregroundStyle(.white).frame(height: 32).contentShape(Rectangle()) }
            .buttonStyle(PressScaleStyle()).accessibilityLabel(h)
    }
    private func row<B: View>(_ title: String, _ time: @escaping () -> String, @ViewBuilder _ b: () -> B) -> some View {
        HStack(spacing: 8) {
            b()
            Spacer()
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ClockColors.orange)
            TimelineView(.periodic(from: .now, by: 1)) { _ in Text(time()).font(.system(size: 25, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(ClockColors.orange) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10).background(back)
    }
    private func round(_ i: String, _ h: String, _ c: Color, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: i).font(.system(size: 14, weight: .bold)).foregroundStyle(c).frame(width: 36, height: 36).background(Circle().fill(c.opacity(0.2))).contentShape(Circle()) }
            .buttonStyle(PressScaleStyle()).accessibilityLabel(h)
    }
}
