import Foundation
import CoreAudio
import AudioToolbox
import SwiftUI

/// Um dispositivo de saída de som do Mac.
struct OutputDevice: Identifiable, Equatable {
    let id: AudioObjectID
    let uid: String
    let name: String
    let transport: UInt32
    var volume: Double?          // nil = volume não ajustável (ex.: HDMI)

    var icon: String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpods.max" }
        if n.contains("airpods pro") { return "airpods.pro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("beats") { return "beats.headphones" }
        if n.contains("homepod") { return "homepod.fill" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return n.contains("fone") || n.contains("headphone") ? "headphones" : "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeAirPlay: return "airplay.audio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        default: return "hifispeaker.fill"
        }
    }
}

/// Saídas de som: lista, dispositivo padrão e volume. É do sistema inteiro, então vale para o Spotify,
/// a Música, o navegador e qualquer outro app. Tudo por eventos do Core Audio (sem ficar perguntando).
final class AudioOutput: ObservableObject {
    static let shared = AudioOutput()
    @Published private(set) var devices: [OutputDevice] = []
    @Published private(set) var currentID: AudioObjectID = 0
    @Published private(set) var volume: Double = 0
    @Published private(set) var muted = false
    var current: OutputDevice? { devices.first { $0.id == currentID } }
    var canSetVolume: Bool { current?.volume != nil }

    private var started = false
    private var listening: AudioObjectID = 0
    /// Até quando ignorar mudanças de volume (feitas pelo próprio app ou troca de dispositivo).
    private var quietUntil = Date.distantPast
    private let system = AudioObjectID(kAudioObjectSystemObject)
    private var volumeBlock: AudioObjectPropertyListenerBlock?

    func start() {
        guard !started else { return }
        started = true
        for sel in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices] {
            var a = addr(sel)
            AudioObjectAddPropertyListenerBlock(system, &a, .main) { [weak self] _, _ in self?.reload() }
        }
        reload()
    }

    func select(_ d: OutputDevice) {
        var a = addr(kAudioHardwarePropertyDefaultOutputDevice)
        var id = d.id
        quiet()
        AudioObjectSetPropertyData(system, &a, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id)
        // sons do sistema acompanham
        var b = addr(kAudioHardwarePropertyDefaultSystemOutputDevice)
        AudioObjectSetPropertyData(system, &b, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id)
        Haptics.tap()
    }

    /// Volume 0…1 de um dispositivo (padrão: o atual). `silent` = não mostrar o aviso no notch.
    /// Devolve false se o Core Audio recusar; aí o nível mostrado não muda.
    @discardableResult
    func setVolume(_ v: Double, of device: AudioObjectID? = nil, silent: Bool = true) -> Bool {
        let id = device ?? currentID
        var val = Float32(min(max(v, 0), 1))
        var a = addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
        if silent { quiet() }
        guard AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &val) == noErr else { return false }
        if id == currentID, muted, val > 0 { setMuted(false, silent: silent) }
        if let i = devices.firstIndex(where: { $0.id == id }) { devices[i].volume = Double(val) }
        if id == currentID { volume = Double(val) }
        return true
    }

    @discardableResult
    func setMuted(_ m: Bool, silent: Bool = true) -> Bool {
        var a = addr(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
        var v: UInt32 = m ? 1 : 0
        if silent { quiet() }
        guard AudioObjectSetPropertyData(currentID, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr else { return false }
        muted = m
        return true
    }

    /// Teclas de volume (quando o NotchFluid as assume): muda e mostra no notch.
    /// false = não mudou nada; a tecla deve seguir para o macOS.
    func step(_ delta: Double) -> Bool {
        guard setVolume(volume + delta) else { return false }
        announce()
        return true
    }
    func toggleMute() -> Bool {
        guard setMuted(!muted) else { return false }
        announce()
        return true
    }
    /// Confere direto no Core Audio qual é a saída atual, sem depender de o aviso de troca ter chegado.
    func refreshIfStale() {
        if let d = get(system, kAudioHardwarePropertyDefaultOutputDevice), d != currentID { reload() }
    }

    private func quiet() { quietUntil = Date().addingTimeInterval(0.6) }
    private func announce() {
        guard Prefs.shared.alertVolume else { return }
        AlertCenter.shared.show(.level(.volume, value: muted ? 0 : volume, muted: muted || volume < 0.001))
    }

    // MARK: leitura

    private func reload() {
        let def: AudioObjectID = get(system, kAudioHardwarePropertyDefaultOutputDevice) ?? 0
        var a = addr(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr else { return }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return }
        var out: [OutputDevice] = []
        for id in ids {
            var sa = addr(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
            var ssize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &sa, 0, nil, &ssize) == noErr, ssize > 0 else { continue }
            let transport: UInt32 = get(id, kAudioDevicePropertyTransportType) ?? 0
            let name = string(id, kAudioObjectPropertyName) ?? L("Saída")
            // agregados internos (o do visualizador do próprio app) e virtuais escondidos não entram
            if name.hasPrefix("NotchFluid") || (get(id, kAudioDevicePropertyIsHidden) as UInt32? ?? 0) != 0 { continue }
            out.append(OutputDevice(id: id, uid: string(id, kAudioDevicePropertyDeviceUID) ?? "\(id)", name: name,
                                    transport: transport, volume: readVolume(id)))
        }
        let changedDevice = def != currentID
        if out != devices { withAnimation(Anim.tab) { devices = out } }
        if changedDevice {
            quiet()
            let first = currentID == 0
            withAnimation(Anim.tab) { currentID = def }
            listenVolume(def)
            if !first {
                LyricFollower.shared.outputChanged(); AudioSpectrum.shared.restart()              // o visualizador segue o dispositivo novo
                NotificationCenter.default.post(name: .nfOutputChanged, object: nil)
            }
        }
        volume = readVolume(def) ?? 0
        muted = readMute(def)
    }

    private func listenVolume(_ id: AudioObjectID) {
        let props: [AudioObjectPropertySelector] = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute]
        if listening != 0, let b = volumeBlock {
            for p in props { var a = addr(p, kAudioObjectPropertyScopeOutput); AudioObjectRemovePropertyListenerBlock(listening, &a, .main, b) }
        }
        let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.volumeChanged() }
        volumeBlock = b; listening = id
        for p in props { var a = addr(p, kAudioObjectPropertyScopeOutput); AudioObjectAddPropertyListenerBlock(id, &a, .main, b) }
    }

    private func volumeChanged() {
        let v = readVolume(currentID) ?? 0, m = readMute(currentID)
        guard abs(v - volume) > 0.001 || m != muted else { return }
        volume = v; muted = m
        if let i = devices.firstIndex(where: { $0.id == currentID }) { devices[i].volume = v }
        if Date() > quietUntil { announce() }
    }

    private func readVolume(_ id: AudioObjectID) -> Double? {
        var a = addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
        guard AudioObjectHasProperty(id, &a) else { return nil }
        var settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(id, &a, &settable) == noErr, settable.boolValue else { return nil }
        var v: Float32 = 0, size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? Double(v) : nil
    }
    private func readMute(_ id: AudioObjectID) -> Bool {
        var a = addr(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
        var v: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr && v != 0
    }

    private func addr(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private func get(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32? {
        var a = addr(s), v: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(o, &a, 0, nil, &size, &v) == noErr ? v : nil
    }
    private func string(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> String? {
        var a = addr(s), v: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(o, &a, 0, nil, &size, &v) == noErr else { return nil }
        return v?.takeRetainedValue() as String?
    }
}
extension Notification.Name { static let nfOutputChanged = Notification.Name("nfOutputChanged") }
