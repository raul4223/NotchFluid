import Foundation
import CoreAudio
import AudioToolbox
import Accelerate

/// Espectro do áudio que está saindo do Mac (process tap do Core Audio, macOS 14.2+).
/// Só ANALISA a energia de 4 faixas de frequência para as barras do notch — nada é gravado nem enviado.
/// Precisa da permissão "Gravação de áudio do sistema" (NSAudioCaptureUsageDescription). Liga só enquanto
/// alguém pede (`acquire`) e desliga quando ninguém precisa (`release`).
final class AudioSpectrum {
    static let shared = AudioSpectrum()

    /// Níveis 0…1 das 4 barras (grave → agudo). Lidos na main pelo desenho das barras.
    private(set) var levels: [Float] = [0, 0, 0, 0]
    /// true quando há sinal de áudio de verdade chegando (senão as barras usam a animação genérica).
    private(set) var hasSignal = false

    private let lock = NSLock()
    private var users = 0
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    /// Liga e desliga a captura. Nunca é a fila que recebe o áudio: a thread do Core Audio entrega cada bloco com a
    /// trava dela na mão, e `AudioDeviceStop` espera essa mesma trava. Numa fila só, os dois se esperam para sempre;
    /// o Core Audio do app inteiro pode parar junto (visto com as teclas de volume: aviso no notch, som sem mudar).
    let queue = DispatchQueue(label: "nf.audio.control", qos: .userInitiated)
    private let ioQueue = DispatchQueue(label: "nf.audio.tap", qos: .userInteractive)

    // FFT
    private let n = 1024
    private lazy var fft = vDSP.FFT(log2n: vDSP_Length(10), radix: .radix2, ofType: DSPSplitComplex.self)
    private lazy var window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
    private var ring = [Float](repeating: 0, count: 1024)
    private var ringFill = 0
    private var sampleRate: Float = 48_000
    private var channels = 2
    private var peak: [Float] = [0.02, 0.02, 0.02, 0.02]     // ganho automático por faixa
    private var smooth: [Float] = [0, 0, 0, 0]
    private var lastSignal = Date.distantPast
    private static let debugFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/NotchFluid/spectrum-debug.log")
    private static let debug = ProcessInfo.processInfo.environment["NF_LOG"] != nil
        || FileManager.default.fileExists(atPath: debugFile.path)
    private var dbg = 0
    private(set) var blocks = 0          // blocos de áudio recebidos (teste)

    func acquire() {
        users += 1
        if users == 1 { queue.async { self.start() } }
    }
    func release() {
        users = max(0, users - 1)
        if users == 0 { queue.async { self.stop() } }
    }

    /// A saída de som mudou: refaz o tap no dispositivo novo.
    func restart() {
        queue.async { guard self.procID != nil else { return }; self.stop(); self.start() }
    }

    func read() -> ([Float], Bool) {
        lock.lock(); defer { lock.unlock() }
        return (levels, hasSignal && Date().timeIntervalSince(lastSignal) < 1.5)
    }

    // MARK: - tap

    private func start() {
        guard procID == nil else { return }
        // exclui o próprio NotchFluid do tap
        var exclude: [NSNumber] = []
        if let me = processObject(for: getpid()) { exclude.append(NSNumber(value: me)) }
        let desc = CATapDescription(__stereoGlobalTapButExcludeProcesses: exclude)
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        desc.name = "NotchFluid visualizer"
        guard AudioHardwareCreateProcessTap(desc, &tapID) == noErr, tapID != kAudioObjectUnknown else {
            NSLog("NotchFluid: process tap indisponível (sem permissão?)"); return
        }
        guard let tapUID: CFString = property(tapID, kAudioTapPropertyUID) else { stop(); return }
        if let asbd: AudioStreamBasicDescription = property(tapID, kAudioTapPropertyFormat) {
            sampleRate = Float(asbd.mSampleRate)
            channels = Int(max(asbd.mChannelsPerFrame, 1))
        }
        var outputUID: CFString = "" as CFString
        if let dev: AudioObjectID = property(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice),
           let uid: CFString = property(dev, kAudioDevicePropertyDeviceUID) { outputUID = uid }

        let agg: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchFluid Tap",
            kAudioAggregateDeviceUIDKey: "com.raul.notchfluid.tap.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID as String,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID as String]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tapUID as String]],
        ]
        guard AudioHardwareCreateAggregateDevice(agg as CFDictionary, &aggID) == noErr else { stop(); return }
        let st = AudioDeviceCreateIOProcIDWithBlock(&procID, aggID, ioQueue) { [weak self] _, input, _, _, _ in
            self?.consume(input)
        }
        guard st == noErr else { stop(); return }
        AudioDeviceStart(aggID, procID)
    }

    private func stop() {
        if let p = procID { AudioDeviceStop(aggID, p); AudioDeviceDestroyIOProcID(aggID, p); procID = nil }
        if aggID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggID); aggID = AudioObjectID(kAudioObjectUnknown) }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID); tapID = AudioObjectID(kAudioObjectUnknown) }
        lock.lock(); levels = [0, 0, 0, 0]; hasSignal = false; lock.unlock()
        ioQueue.async { self.smooth = [0, 0, 0, 0] }
    }

    // MARK: - análise (ioQueue)

    private func consume(_ list: UnsafePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard let buf = abl.first, let data = buf.mData else { return }
        blocks += 1
        let ch = max(Int(buf.mNumberChannels), 1)
        let frames = Int(buf.mDataByteSize) / (MemoryLayout<Float>.size * ch)
        let p = data.assumingMemoryBound(to: Float.self)
        for i in 0..<frames {
            var s: Float = 0
            for c in 0..<ch { s += p[i * ch + c] }
            ring[ringFill] = s / Float(ch)
            ringFill += 1
            if ringFill == n { analyze(); ringFill = n / 2; ring.replaceSubrange(0..<n/2, with: ring[n/2..<n]) }   // 50% overlap
        }
    }

    private func analyze() {
        var x = [Float](repeating: 0, count: n)
        vDSP.multiply(ring, window, result: &x)
        var re = [Float](repeating: 0, count: n / 2), im = [Float](repeating: 0, count: n / 2)
        var mags = [Float](repeating: 0, count: n / 2)
        re.withUnsafeMutableBufferPointer { rp in
            im.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                x.withUnsafeBytes { xb in
                    vDSP_ctoz(xb.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(n / 2))
                }
                fft?.forward(input: split, output: &split)
                vDSP.absolute(split, result: &mags)
            }
        }
        // faixas: grave 40–250 Hz, médio-grave 250–1k, médio-agudo 1k–4k, agudo 4k–14k
        let edges: [Float] = [40, 250, 1000, 4000, 14000]
        let binHz = sampleRate / Float(n)
        var out: [Float] = []
        for b in 0..<4 {
            let lo = max(1, Int(edges[b] / binHz)), hi = min(n / 2 - 1, max(lo + 1, Int(edges[b + 1] / binHz)))
            var e: Float = 0
            vDSP_meanv(Array(mags[lo...hi]), 1, &e, vDSP_Length(hi - lo + 1))
            // ganho automático: normaliza pelo pico recente da faixa (decai devagar)
            peak[b] = max(e, peak[b] * 0.995, 0.0005)
            var v = min(e / peak[b], 1)
            v = powf(v, 0.8)
            // ataque rápido, queda suave
            smooth[b] = v > smooth[b] ? smooth[b] + (v - smooth[b]) * 0.6 : smooth[b] + (v - smooth[b]) * 0.18
            out.append(smooth[b])
        }
        var rms: Float = 0
        vDSP_rmsqv(ring, 1, &rms, vDSP_Length(n))
        if Self.debug { dbg += 1; if dbg % 45 == 0 {
            let line = String(format: "rms=%.4f ", rms) + out.map { String(format: "%.2f", $0) }.joined(separator: " ") + "\n"
            if let h = try? FileHandle(forWritingTo: Self.debugFile) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        } }
        lock.lock()
        levels = out
        if rms > 0.002 { hasSignal = true; lastSignal = Date() }
        lock.unlock()
    }

    // MARK: - utilidades Core Audio

    private func processObject(for pid: pid_t) -> AudioObjectID? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var p = pid, obj = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        let st = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr,
                                            UInt32(MemoryLayout<pid_t>.size), &p, &size, &obj)
        return st == noErr && obj != kAudioObjectUnknown ? obj : nil
    }

    private func property<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> T? {
        var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        let ptr = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<T>.alignment)
        defer { ptr.deallocate() }
        guard AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, ptr) == noErr else { return nil }
        return ptr.load(as: T.self)
    }
}
