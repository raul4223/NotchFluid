import AVFoundation
import CoreAudio
import AudioToolbox

/// Som só do app que está tocando (o resto do Mac, como uma chamada, fica de fora). Nada é gravado.
/// Como em `AudioSpectrum`, a fila que recebe o áudio nunca é a que liga e desliga.
final class PlayerTap {
    private let control = DispatchQueue(label: "nf.follow.control", qos: .utility)
    private let io = DispatchQueue(label: "nf.follow.tap", qos: .userInitiated)
    private var tap = AudioObjectID(kAudioObjectUnknown), agg = AudioObjectID(kAudioObjectUnknown), proc: AudioDeviceIOProcID?
    private let bundle: String, mute: Bool, onAudio: (AVAudioPCMBuffer) -> Void

    init(bundle: String, mute: Bool = false, onAudio: @escaping (AVAudioPCMBuffer) -> Void) { self.bundle = bundle; self.mute = mute; self.onAudio = onAudio }

    /// Pode ser chamado de novo: se já estiver ligado, não faz nada; se o player ainda não abriu o som, tenta outra vez.
    func start() { control.async { if self.proc == nil { self.open() } } }
    func stop() { control.async { self.close() } }
    /// A saída de som mudou.
    func restart() { control.async { guard self.proc != nil else { return }; self.close(); self.open() } }

    private func open() {
        let ps = Self.processes(of: bundle)
        guard !ps.isEmpty else { return }
        let d = CATapDescription(stereoMixdownOfProcesses: ps)
        d.isPrivate = true; d.muteBehavior = mute ? .mutedWhenTapped : .unmuted; d.name = "NotchFluid lyrics"
        guard AudioHardwareCreateProcessTap(d, &tap) == noErr, tap != kAudioObjectUnknown else { return }
        guard var asbd = Self.get(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription()),
              let uid = Self.get(tap, kAudioTapPropertyUID, "" as CFString),
              let dev = Self.get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)),
              let out = Self.get(dev, kAudioDevicePropertyDeviceUID, "" as CFString) else { close(); return }
        let desc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchFluid Lyrics", kAudioAggregateDeviceUIDKey: "com.raul.notchfluid.lyrics.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: out as String, kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true, kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: out as String]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: uid as String]]]
        guard AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agg) == noErr else { close(); return }
        // o tap declara a taxa dele (48 kHz), mas o som chega na taxa da saída; sem isto, em 44,1 kHz a música soaria acelerada
        if let rate = Self.get(agg, kAudioDevicePropertyNominalSampleRate, Float64(0)), rate > 0 { asbd.mSampleRate = rate }
        guard let format = AVAudioFormat(streamDescription: &asbd) else { close(); return }
        // junta 0,2 s de som por vez: entregar cada pedacinho do Core Audio (100 por segundo) custava mais que reconhecer
        let onAudio = onAudio, room = AVAudioFrameCount(format.sampleRate / 5), size = Int(format.streamDescription.pointee.mBytesPerFrame)
        var acc: AVAudioPCMBuffer?                  // só na fila `io`
        let st = AudioDeviceCreateIOProcIDWithBlock(&proc, agg, io) { _, input, _, _, _ in
            let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard size > 0, let first = from.first, first.mDataByteSize > 0 else { return }
            let n = AVAudioFrameCount(Int(first.mDataByteSize) / size)
            if acc == nil { acc = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room + n) }
            guard let b = acc, b.frameLength + n <= b.frameCapacity else { acc = nil; return }
            let at = Int(b.frameLength) * size
            b.frameLength += n
            let to = UnsafeMutableAudioBufferListPointer(b.mutableAudioBufferList)
            for i in 0..<min(from.count, to.count) {
                if let x = from[i].mData, let y = to[i].mData { memcpy(y + at, x, min(Int(from[i].mDataByteSize), Int(n) * size)) }
            }
            if b.frameLength >= room { acc = nil; onAudio(b) }
        }
        guard st == noErr, AudioDeviceStart(agg, proc) == noErr else { close(); return }
    }
    private func close() {
        if let p = proc { AudioDeviceStop(agg, p); AudioDeviceDestroyIOProcID(agg, p); proc = nil }
        if agg != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(agg); agg = AudioObjectID(kAudioObjectUnknown) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = AudioObjectID(kAudioObjectUnknown) }
    }

    private static func get<T>(_ o: AudioObjectID, _ sel: AudioObjectPropertySelector, _ zero: T) -> T? {
        var a = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var v = zero, s = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(o, &a, 0, nil, &s, $0) } == noErr ? v : nil
    }
    /// Os processos de som do app e dos auxiliares dele.
    private static func processes(of bundle: String) -> [AudioObjectID] {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let sys = AudioObjectID(kAudioObjectSystemObject); var size = UInt32(0)
        guard !bundle.isEmpty, AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var l = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &l) == noErr else { return [] }
        // o som das páginas do Safari sai por um processo do WebKit, não por um dele
        let names = bundle.hasPrefix("com.apple.Safari") ? [bundle, "com.apple.WebKit"] : [bundle]
        return l.filter { let b = (get($0, kAudioProcessPropertyBundleID, "" as CFString) as String?) ?? ""; return names.contains { b == $0 || b.hasPrefix($0 + ".") } }
    }
}
