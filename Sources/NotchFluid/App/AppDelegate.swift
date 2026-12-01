import AppKit
final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: NotchWindowController!
    func applicationDidFinishLaunching(_ n: Notification) {
        controller = NotchWindowController()
        controller.show()
        NowPlayingService.shared.start()
        CalendarService.shared.start()
        FullscreenMonitor.shared.start()
        AgentMonitor.shared.start()
        Updater.shared.isBusy = { [weak self] in self?.controller.vm.state == .open }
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
    func applicationWillTerminate(_ n: Notification) { NowPlayingService.shared.stop() }
}
