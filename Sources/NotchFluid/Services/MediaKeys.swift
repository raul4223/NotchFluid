import AppKit
import ApplicationServices

/// Acesso de Acessibilidade (usado para assumir as teclas de volume/brilho e ler avisos de mensagens).
enum Accessibility {
    static var granted: Bool { AXIsProcessTrusted() }
    /// Mostra o pedido do sistema (uma vez) e abre o painel certo.
    static func request() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }
    static func openPane() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

/// Assume as teclas de volume e brilho para o nível aparecer só no notch, sem o indicador do macOS.
/// Olha exclusivamente essas teclas (eventos NX_SYSDEFINED); o que é digitado nunca passa por aqui.
final class MediaKeys {
    static let shared = MediaKeys()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private(set) var active = false

    func update() {
        let want = Prefs.shared.replaceSystemHUD && Accessibility.granted
        if want && tap == nil { install() } else if !want && tap != nil { remove() }
    }

    private func install() {
        let mask = CGEventMask(1 << 14)                    // NX_SYSDEFINED
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: { _, type, event, _ in
            MediaKeys.shared.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil) else { return }
        let s = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), s, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        tap = t; source = s; active = true
    }

    private func remove() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t) }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil; source = nil; active = false
    }

    /// true = tecla tratada aqui (o sistema não a recebe).
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return false
        }
        guard let e = NSEvent(cgEvent: event), e.type == .systemDefined, e.subtype.rawValue == 8 else { return false }
        let key = Int32((e.data1 & 0xFFFF0000) >> 16)
        let down = ((e.data1 & 0xFF00) >> 8) == 0x0A
        let mods = e.modifierFlags
        if mods.contains(.option) && !mods.contains(.shift) { return false }     // ⌥+tecla abre os Ajustes do Sistema
        let unit = mods.contains([.option, .shift]) ? 1.0 / 64 : 1.0 / 16
        let audio = AudioOutput.shared
        switch key {
        case NX_KEYTYPE_SOUND_UP, NX_KEYTYPE_SOUND_DOWN:
            if down { audio.refreshIfStale() }
            guard audio.canSetVolume, Prefs.shared.alertVolume else { return false }
            if down { return audio.step(key == NX_KEYTYPE_SOUND_UP ? unit : -unit) }
            return true
        case NX_KEYTYPE_MUTE:
            if down { audio.refreshIfStale() }
            guard audio.canSetVolume, Prefs.shared.alertVolume else { return false }
            if down && (e.data1 & 0x1) == 0 { return audio.toggleMute() }
            return true
        case NX_KEYTYPE_BRIGHTNESS_UP, NX_KEYTYPE_BRIGHTNESS_DOWN:
            guard Prefs.shared.alertBrightness, Brightness.shared.value != nil else { return false }
            if down { return Brightness.shared.step(key == NX_KEYTYPE_BRIGHTNESS_UP ? unit : -unit) }
            return true
        default: return false
        }
    }
}
