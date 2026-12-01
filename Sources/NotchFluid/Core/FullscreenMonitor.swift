import AppKit
import CoreGraphics

/// Detecta se o app da frente está em tela cheia (janela de layer 0 cobrindo a tela inteira).
final class FullscreenMonitor: ObservableObject {
    static let shared = FullscreenMonitor()
    @Published private(set) var frontmostIsFullscreen = false
    private let queue = DispatchQueue(label: "notchfluid.fullscreen", qos: .utility)
    private var timer: DispatchSourceTimer?

    func start() {
        guard timer == nil else { return }
        let nc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            nc.addObserver(forName: n, object: nil, queue: nil) { [weak self] _ in self?.queue.async { self?.evaluate() } }
        }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.3, repeating: 1.5, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in self?.evaluate() }
        t.resume(); timer = t
    }

    private func evaluate() {
        var full = false
        let screen = DispatchQueue.main.sync { NotchGeometry.current().screen.frame }
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for w in list {
                guard (w[kCGWindowOwnerPID as String] as? Int32) == pid || (w[kCGWindowOwnerPID as String] as? Int) == Int(pid),
                      (w[kCGWindowLayer as String] as? Int) == 0,
                      let b = w[kCGWindowBounds as String] as? [String: Any],
                      let bw = b["Width"] as? Double, let bh = b["Height"] as? Double else { continue }
                if abs(bw - screen.width) <= 2 && abs(bh - screen.height) <= 2 { full = true; break }
            }
        }
        if full != frontmostIsFullscreen { DispatchQueue.main.async { self.frontmostIsFullscreen = full } }
    }
}
