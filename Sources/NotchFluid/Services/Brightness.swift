import Foundation
import CoreGraphics

/// Brilho da tela interna (DisplayServices, o mesmo framework que o macOS usa). Sem ele, o recurso fica desligado.
final class Brightness {
    static let shared = Brightness()
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias Callback = @convention(c) (CFNotificationCenter?, UnsafeMutableRawPointer?, CFNotificationName?, UnsafeRawPointer?, CFDictionary?) -> Void
    private typealias RegFn = @convention(c) (CGDirectDisplayID, CGDirectDisplayID, Callback) -> Int32

    private let getFn: GetFn?
    private let setFn: SetFn?
    private let regFn: RegFn?
    private var last: Double = -1
    private var windowStart = Date.distantPast
    private var windowValue: Double = 0
    private var quietUntil = Date.distantPast
    private var started = false

    private init() {
        let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        getFn = dlsym(h, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetFn.self) }
        setFn = dlsym(h, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetFn.self) }
        regFn = dlsym(h, "DisplayServicesRegisterForBrightnessChangeNotifications").map { unsafeBitCast($0, to: RegFn.self) }
    }

    private var display: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0
        CGGetActiveDisplayList(8, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    var value: Double? {
        guard let d = display, let getFn else { return nil }
        var v: Float = 0
        return getFn(d, &v) == 0 ? Double(v) : nil
    }

    func start() {
        guard !started, let d = display, let regFn else { return }
        started = true
        last = value ?? -1; windowValue = last
        _ = regFn(d, d) { _, _, _, _, _ in DispatchQueue.main.async { Brightness.shared.changed() } }
    }

    /// Só avisa em mudanças rápidas (teclas, Central de Controle). O ajuste automático pela luz do
    /// ambiente anda devagar e não deve acender o notch.
    private func changed() {
        guard let v = value else { return }
        let now = Date()
        if now.timeIntervalSince(windowStart) > 0.35 { windowStart = now; windowValue = last }
        last = v
        guard abs(v - windowValue) >= 0.035 || showing(now) else { return }
        shownAt = now
        guard now > quietUntil, Prefs.shared.alertBrightness else { return }
        AlertCenter.shared.show(.level(.brightness, value: v, muted: false))
    }
    private var shownAt = Date.distantPast
    private func showing(_ now: Date) -> Bool { now.timeIntervalSince(shownAt) < 0.4 }

    func step(_ delta: Double) -> Bool {
        guard let d = display, let setFn, let v = value else { return false }
        let n = min(max(v + delta, 0), 1)
        quietUntil = Date().addingTimeInterval(0.6)
        guard setFn(d, Float(n)) == 0 else { return false }
        last = n
        if Prefs.shared.alertBrightness { AlertCenter.shared.show(.level(.brightness, value: n, muted: false)) }
        return true
    }
}
