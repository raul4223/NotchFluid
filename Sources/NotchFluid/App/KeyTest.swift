import AppKit
import CoreAudio
import AudioToolbox

/// `--test-volume-keys arquivo`: envia teclas de volume de verdade (−, −, +, +), anota o volume que o Core Audio
/// informa depois de cada uma e sai sem iniciar o app. Quem trata as teclas é a cópia que já está aberta.
/// Abrir com `open -n -g`, para usar a permissão de Acessibilidade.
enum KeyTest {
    static func runIfAsked() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--stress-spectrum"), i + 1 < a.count { stressSpectrum(a[i + 1]) }
        guard let i = a.firstIndex(of: "--test-volume-keys"), i + 1 < a.count else { return }
        var log = "acessibilidade: \(Accessibility.granted)\ninício: \(level())\n"
        for (name, key) in [("−", NX_KEYTYPE_SOUND_DOWN), ("−", NX_KEYTYPE_SOUND_DOWN), ("+", NX_KEYTYPE_SOUND_UP), ("+", NX_KEYTYPE_SOUND_UP)] {
            press(key); usleep(700_000)
            log += "\(name): \(level())\n"
        }
        try? log.write(toFile: a[i + 1], atomically: true, encoding: .utf8)
        exit(0)
    }

    /// `--stress-spectrum arquivo`: liga e desliga o visualizador por 9 s e avisa se ele travar (ver `AudioSpectrum.queue`).
    /// Precisa de algum som tocando.
    private static func stressSpectrum(_ file: String) -> Never {
        let sp = AudioSpectrum.shared, end = Date().addingTimeInterval(9)
        var cycles = 0, stuck = false
        AudioOutput.shared.start()
        while Date() < end, !stuck {
            let seen = sp.blocks
            sp.acquire()
            let on = DispatchSemaphore(value: 0); sp.queue.async { on.signal() }
            stuck = on.wait(timeout: .now() + 5) == .timedOut
            for _ in 0..<100 where sp.blocks < seen + 2 { usleep(3_000) }
            // a fila ocupada faz o áudio chegar bem na hora de desligar, que é quando travava
            sp.queue.async { usleep(30_000) }
            sp.release()
            let off = DispatchSemaphore(value: 0); sp.queue.async { off.signal() }
            stuck = stuck || off.wait(timeout: .now() + 5) == .timedOut
            cycles += 1
        }
        // quem roda o teste troca a saída de som agora: `app` tem de acompanhar `sistema`
        var log = "ciclos: \(cycles), áudio recebido: \(sp.blocks), travou: \(stuck)\n"
        var last = ""
        while Date() < end.addingTimeInterval(5) {
            let line = "app: \(AudioOutput.shared.currentID), sistema: \(level())\n"
            if line != last { log += line; last = line; try? log.write(toFile: file, atomically: true, encoding: .utf8) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        try? (log + "fim\n").write(toFile: file, atomically: true, encoding: .utf8)
        exit(0)
    }

    private static func press(_ key: Int32) {
        for state in [0x0A, 0x0B] {
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)), timestamp: 0,
                               windowNumber: 0, context: nil, subtype: 8, data1: Int(key) << 16 | state << 8, data2: -1)?
                .cgEvent?.post(tap: .cghidEventTap)
        }
    }

    private static func level() -> String {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var dev: AudioObjectID = 0, size: UInt32 = 4, v: Float32 = -1
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &dev)
        a = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioObjectPropertyScopeOutput, mElement: 0)
        AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v)
        return "saída \(dev), volume \(v)"
    }
}
