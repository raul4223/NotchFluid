import AVFoundation
import NaturalLanguage
import Speech
import SwiftUI

/// Beta: faz a letra comum acompanhar a música, ouvindo o player com o reconhecedor do macOS (tudo no Mac).
/// Liga sozinho, só quando a letra não é sincronizada e a música começou do início. No fim, guarda o tempo de cada linha
/// em `LearnedLyrics`; pulou, avançou ou saiu ruim, não guarda nada. Usar só na main.
final class LyricFollower: ObservableObject {
    static let shared = LyricFollower()
    enum Status: Equatable { case idle, listening, needsLanguage(String), downloading(String) }
    @Published private(set) var status = Status.idle
    /// Linha cantada agora, enquanto ouve pela primeira vez.
    @Published private(set) var line: Int?

    /// Só vale ouvir desde o começo: assim nunca sobra letra pela metade.
    private static let startLimit = 15.0
    /// Quanto falta para o fim e já conta como ouvida inteira (o crossfade dos players come até 12 s).
    private static let endSlack = 12.0

    private var session: FollowSession?
    private var preparing: TrackKey?
    private var timer: Timer?
    private var missing: Locale?
    private var doubt: Date?

    func start() {
        for n in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.update() }
        }
    }

    private var relaxed: Bool {
        let i = ProcessInfo.processInfo
        return !i.isLowPowerModeEnabled && i.thermalState != .serious && i.thermalState != .critical
    }

    /// A música, a letra, os Ajustes ou a energia mudaram.
    func update() {
        let p = NowPlayingService.shared, l = LyricsService.shared, prefs = Prefs.shared
        let wanted = prefs.lyricFollow && prefs.onlineLyrics && relaxed && p.hasTrack && !p.isVideo && l.available && !l.synced && (60...900).contains(p.duration)
        if session != nil, !wanted { Self.log("para: não quer mais; faixa \(p.hasTrack) letra \(l.available) sinc \(l.synced) dur \(p.duration)") }
        guard wanted else { end(); setStatus(.idle); return }
        let key = TrackKey(title: p.title, artist: p.artist, album: p.album, duration: p.duration), pos = p.position()
        if let s = session {
            if s.key == key {
                // pausado, o player pode informar a posição errada (até zero): vale a nossa até voltar a tocar
                if !p.isPlaying { doubt = nil; s.anchor(s.position(), playing: false); return }
                if abs(s.position() - pos) < 2.5 { doubt = nil; s.anchor(pos, playing: true); return }
                // salto: às vezes é só um aviso incompleto do player, então confirma antes de desistir
                s.anchor(s.position(), playing: true)
                if doubt == nil { doubt = Date() }
                if Date().timeIntervalSince(doubt!) < 1.2 { return }
            }
            Self.log("para: guardada \(s.position()) player \(pos) tocando \(p.isPlaying) mesma \(s.key == key) \(key)")
            end()                                   // outra música, ou avançou/voltou
        }
        guard p.isPlaying, pos < Self.startLimit, preparing != key, !LearnedLyrics.shared.gaveUp(on: key) else {
            if status == .listening { setStatus(.idle) }
            return
        }
        preparing = key
        let lines = l.lines.map(\.text), bundle = p.sourceBundleID
        Task { @MainActor in
            let locale = await Self.locale(for: lines)
            let ready = if let locale { await Self.installed(locale) } else { false }
            guard self.preparing == key else { return }
            self.preparing = nil
            guard let locale else { return }
            guard ready else { self.missing = locale; self.setStatus(.needsLanguage(Self.name(locale))); return }
            // confere de novo: a música pode ter mudado enquanto isso
            let p = NowPlayingService.shared, l = LyricsService.shared
            guard self.session == nil, p.isPlaying, l.available, !l.synced, l.lines.map(\.text) == lines, p.position() < Self.startLimit + 3,
                  TrackKey(title: p.title, artist: p.artist, album: p.album, duration: p.duration) == key else { return }
            let s = FollowSession(key: key, lines: lines, locale: locale, bundle: bundle) { [weak self] s, i in
                guard let self, self.session === s, self.line != i else { return }
                withAnimation(.easeOut(duration: 0.3)) { self.line = i }
            }
            self.session = s
            s.anchor(p.position(), playing: true)
            self.setStatus(.listening)
            Self.log("começa em \(p.position())")
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
            t.tolerance = 0.3
            RunLoop.main.add(t, forMode: .common)
            self.timer = t
        }
    }

    func outputChanged() { session?.outputChanged() }

    private func tick() {
        guard let s = session else { return }
        if s.position() >= s.key.duration - 2 { end(); setStatus(.idle); return }
        s.keepAlive()
        if doubt != nil { update() }
    }

    private func end() {
        preparing = nil; doubt = nil; timer?.invalidate(); timer = nil
        guard let s = session else { return }
        session = nil; line = nil
        guard s.position() >= s.key.duration - Self.endSlack else { s.cancel(); Self.log("descartada"); return }
        let key = s.key
        s.finish { lines, heard in
            Self.log("fim: guardou \(lines != nil), ouviu \(heard)")
            if let lines { LearnedLyrics.shared.save(lines, for: key); LyricsService.shared.learned(lines, for: key) }
            else if heard { LearnedLyrics.shared.fail(key) }        // ouviu, mas não deu para confiar
        }
    }

    /// `--follow-log`: diz no terminal o que a escuta decidiu (testes).
    static let logging = CommandLine.arguments.contains("--follow-log")
    static func log(_ s: @autoclosure () -> String) { if logging { print("letra:", s()); fflush(stdout) } }

    private func setStatus(_ s: Status) {
        if case .downloading = status, s == .idle { return }
        if status != s { status = s }
    }

    // MARK: idioma

    static func name(_ l: Locale) -> String {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en").localizedString(forLanguageCode: l.language.languageCode?.identifier ?? "") ?? l.identifier
    }
    static func locale(for lines: [String]) async -> Locale? {
        let r = NLLanguageRecognizer(); r.processString(lines.joined(separator: "\n"))
        guard let code = r.dominantLanguage?.rawValue else { return nil }
        // preferidos do reconhecedor quando a letra só diz a língua, não o país
        let id = ["pt": "pt-BR", "en": "en-US", "es": "es-ES", "fr": "fr-FR", "de": "de-DE", "it": "it-IT"][code] ?? code
        return await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id))
    }
    static func installed(_ l: Locale) async -> Bool {
        await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == l.identifier(.bcp47) }
    }
    /// Baixa o pacote do idioma que faltou. Só com o clique da pessoa.
    func downloadLanguage() {
        guard let l = missing, case .needsLanguage(let n) = status else { return }
        status = .downloading(n)
        Task { @MainActor in
            let t = SpeechTranscriber(locale: l, preset: .transcription)
            if let r = try? await AssetInventory.assetInstallationRequest(supporting: [t]) { try? await r.downloadAndInstall() }
            let ok = await Self.installed(l)
            self.status = ok ? .idle : .needsLanguage(n)
            if ok { self.missing = nil; self.update() }
        }
    }
}

/// Uma música sendo ouvida.
final class FollowSession: @unchecked Sendable {
    let key: TrackKey
    private let lines: [String], locale: Locale
    private let onLine: (FollowSession, Int?) -> Void
    private var tap: PlayerTap!
    private let work = DispatchQueue(label: "nf.follow.work", qos: .utility)

    // posição da música: escrita na main, lida também na fila de trabalho
    private let lock = NSLock()
    private var at = 0.0, since = Date(), playing = false

    // só na fila `work`
    private var aligner: LyricAligner
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var format: AVAudioFormat?, converter: AVAudioConverter?
    private var fed = 0.0, offset = 0.0, over = false

    private var analyzer: SpeechAnalyzer?
    private var setup: Task<Void, Never>?, results: Task<Void, Never>?

    init(key: TrackKey, lines: [String], locale: Locale, bundle: String, mute: Bool = false, onLine: @escaping (FollowSession, Int?) -> Void) {
        self.key = key; self.lines = lines; self.locale = locale; self.onLine = onLine
        aligner = LyricAligner(lines: lines)
        tap = PlayerTap(bundle: bundle, mute: mute) { [weak self] b in
            guard let self else { return }
            let pos = self.position()
            self.work.async { self.feed(b, at: pos) }
        }
        setup = Task(priority: .utility) { await self.prepare() }
    }

    func position() -> Double { lock.withLock { at + (playing ? Date().timeIntervalSince(since) : 0) } }
    func anchor(_ pos: Double, playing p: Bool) {
        let changed = lock.withLock { () -> Bool in let c = playing != p; at = pos; since = Date(); playing = p; return c }
        if changed { p ? tap.start() : tap.stop() }
    }
    /// O player pode demorar a abrir o som: tenta de novo.
    func keepAlive() { if lock.withLock({ playing }) { tap.start() } }
    func outputChanged() { tap.restart() }

    private func prepare() async {
        let t = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [.audioTimeRange])
        let a = SpeechAnalyzer(modules: [t], options: .init(priority: .utility, modelRetention: .whileInUse))
        let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t])
        let (stream, c) = AsyncStream<AnalyzerInput>.makeStream()
        do {
            let ctx = AnalysisContext()          // a letra serve de dica para o reconhecedor
            ctx.contextualStrings[.general] = Array(Array(Set(lines.filter { !$0.isEmpty })).prefix(100))
            try await a.setContext(ctx)
            try await a.prepareToAnalyze(in: f)
            try await a.start(inputSequence: stream)
        } catch { NSLog("NotchFluid: letra pelo som indisponível: \(error)"); return }
        analyzer = a
        results = Task(priority: .utility) { [weak self] in
            do { for try await r in t.results { self?.got(r.text, final: r.isFinal) } } catch {}
        }
        work.sync { if over { c.finish() } else { format = f; input = c } }
    }

    private func feed(_ b: AVAudioPCMBuffer, at pos: Double) {
        guard !over, let format, let input else { return }
        if converter?.inputFormat != b.format { converter = AVAudioConverter(from: b.format, to: format) }
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * format.sampleRate / b.format.sampleRate) + 64) else { return }
        var used = false
        converter.convert(to: out, error: nil) { _, s in
            if used { s.pointee = .noDataNow; return nil }
            used = true; s.pointee = .haveData; return b
        }
        guard out.frameLength > 0 else { return }
        fed += Double(out.frameLength) / format.sampleRate; offset = pos - fed
        input.yield(AnalyzerInput(buffer: out))
    }

    private func got(_ text: AttributedString, final: Bool) {
        work.async {
            var hs: [LyricAligner.Heard] = []
            for r in text.runs {
                guard let range = r.audioTimeRange else { continue }
                let ws = LyricAligner.split(String(text[r.range].characters))
                for (i, w) in ws.enumerated() {
                    hs.append(.init(word: w, time: range.start.seconds + range.duration.seconds * Double(i) / Double(ws.count) + self.offset))
                }
            }
            if final { self.aligner.add(hs) }
            guard !self.over else { return }
            let line = self.aligner.line(with: final ? [] : hs)
            DispatchQueue.main.async { self.onLine(self, line) }
        }
    }

    private func close() { tap.stop(); work.async { self.over = true; self.input?.finish(); self.input = nil } }

    func cancel() {
        close()
        Task { await setup?.value; await analyzer?.cancelAndFinishNow(); results?.cancel() }
    }
    /// `done(linhas, ouviu)` na main: linhas = nil quando não dá para confiar no resultado.
    func finish(_ done: @escaping ([LyricLine]?, Bool) -> Void) {
        close()
        Task(priority: .utility) {
            await setup?.value
            try? await analyzer?.finalizeAndFinishThroughEndOfInput()
            await results?.value
            work.async {
                let t = self.aligner.timeline(), heard = self.aligner.heard.count >= 20
                let ls = t.reliable ? t.starts.sorted { $0.key < $1.key }.map { LyricLine(time: $0.value, text: self.lines[$0.key]) } : nil
                DispatchQueue.main.async { done(ls, heard) }
            }
        }
    }
}
