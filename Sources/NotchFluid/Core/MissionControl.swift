import AppKit
import CoreGraphics

/// Percebe o Mission Control aberto, seja por canto da tela, tecla, gesto ou Dock. Não há aviso público do sistema: o sinal é
/// a faixa das mesas, uma janela do sistema da largura da tela que só existe enquanto ele está aberto. (A janela do Dock,
/// na camada 20, não serve: fica na tela o tempo todo.) Só trabalha entre `watch` e `stop`.
final class MissionControl {
    static let shared = MissionControl()
    private let queue = DispatchQueue(label: "notchfluid.missioncontrol", qos: .userInitiated)
    private var timer: DispatchSourceTimer?

    /// `opened` na main quando ele abre; `closed` quando some. Depois disso para sozinho.
    func watch(opened: @escaping () -> Void, closed: @escaping () -> Void) {
        stop()
        var open = false
        let widths = NSScreen.screens.map(\.frame.width), t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.5, repeating: 0.15, leeway: .milliseconds(30))
        t.setEventHandler { [weak self] in
            let now = Self.isOpen(widths)
            guard now != open else { return }
            open = now
            DispatchQueue.main.async {
                guard let self, self.timer === t else { return }
                if now { opened() } else { self.stop(); closed() }
            }
        }
        timer = t; t.resume()
    }
    func stop() { timer?.cancel(); timer = nil }

    static func isOpen(_ widths: [CGFloat]) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { w in
            guard let layer = w[kCGWindowLayer as String] as? Int, (14...19).contains(layer), let b = w[kCGWindowBounds as String] as? [String: Any], let width = b["Width"] as? Double,
                  widths.contains(where: { abs($0 - width) <= 2 }), let pid = w[kCGWindowOwnerPID as String] as? Int32 else { return false }
            let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            return id == "com.apple.WindowManager" || id == "com.apple.dock"
        }
    }
}
