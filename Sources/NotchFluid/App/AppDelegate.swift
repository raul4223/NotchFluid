import AppKit
import Combine
final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: NotchWindowController!
    private var bag = Set<AnyCancellable>()
    private var permissionTimer: Timer?
    func applicationDidFinishLaunching(_ n: Notification) {
        EditMenu.install()
        controller = NotchWindowController()
        controller.show()
        // --demo-clock (gravação do README): sem música e sem agentes de quem está gravando
        let demo = CommandLine.arguments.contains("--demo-clock")
        if !demo { NowPlayingService.shared.start() }
        CalendarService.shared.start()
        FullscreenMonitor.shared.start()
        AudioOutput.shared.start()
        LyricFollower.shared.start()
        Brightness.shared.start()
        if !demo { DeviceBattery.shared.start() }
        LockScreen.shared.start()
        wirePrefs()
        if !demo { AgentMonitor.shared.start() }
        Updater.shared.isBusy = { [weak self] in self?.controller.vm.state == .open || LyricsEditor.shared.active && LyricsEditor.shared.changed }
        Updater.shared.start()
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--fake-agent"), i + 1 < args.count {
            // --fake-agent claude  ou  --fake-agent claude,codex (vários ao mesmo tempo)
            let ks = args[i + 1].split(separator: ",").compactMap { AgentKind(rawValue: String($0)) }
            AgentMonitor.shared.startFake(ks)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.controller.reposition() }
    }
    /// Liga e desliga os serviços opcionais conforme os Ajustes.
    private func wirePrefs() {
        let p = Prefs.shared
        p.$alertDownloads.receive(on: DispatchQueue.main).sink { _ in DownloadWatcher.shared.update() }.store(in: &bag)
        p.$alertMessages.combineLatest(p.$replaceSystemHUD).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateAccessibilityServices() }.store(in: &bag)
        p.$agentReply.combineLatest(p.$agentApprove).receive(on: DispatchQueue.main).sink { _ in AgentBridge.shared.update() }.store(in: &bag)
        p.$onlineLyrics.dropFirst().receive(on: DispatchQueue.main).sink { _ in LyricsService.shared.reset() }.store(in: &bag)
        p.$lyricFollow.receive(on: DispatchQueue.main).sink { _ in LyricFollower.shared.update() }.store(in: &bag)
        p.$calHidden.map { _ in () }.merge(with: p.$calReminders.map { _ in () }).dropFirst(2).receive(on: DispatchQueue.main)
            .sink { CalendarService.shared.refresh(); CalendarModel.shared.load() }.store(in: &bag)
    }
    private func updateAccessibilityServices() {
        MessageBridge.shared.update(); MediaKeys.shared.update()
        permissionTimer?.invalidate(); permissionTimer = nil
        // o macOS não avisa quando a permissão é dada: confere por um tempo depois de ligar o recurso
        guard Prefs.shared.alertMessages || Prefs.shared.replaceSystemHUD, !Accessibility.granted else { return }
        var left = 100
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] t in
            left -= 1
            if Accessibility.granted { self?.updateAccessibilityServices() } else if left <= 0 { t.invalidate() }
        }
    }
    func applicationWillTerminate(_ n: Notification) { NowPlayingService.shared.stop(); AgentBridge.shared.stopServer() }
}
