import AppKit
struct NotchGeometry {
    let screen: NSScreen
    let notchSize: CGSize      // tamanho do notch físico (pt)
    let hasNotch: Bool

    static func current() -> NotchGeometry {
        let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main!
        let top = screen.safeAreaInsets.top
        if top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            let w = screen.frame.width - l.width - r.width
            return .init(screen: screen, notchSize: CGSize(width: w, height: top), hasNotch: true)
        }
        return .init(screen: screen, notchSize: CGSize(width: 200, height: 32), hasNotch: false)
    }
}
