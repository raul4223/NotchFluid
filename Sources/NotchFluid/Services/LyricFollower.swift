import AVFoundation
import NaturalLanguage
import Speech
import SwiftUI

/// Beta: faz a letra comum acompanhar a música, ouvindo o player com o reconhecedor do macOS (tudo no Mac).
/// Liga sozinho, só quando a letra não é sincronizada e a música começou do início. No fim, guarda o tempo de cada linha
/// em `LearnedLyrics`. Parou depois de 65%: guarda esse começo, e na próxima vez mostra o que já tem e ouve só o resto.
/// Parou antes disso ou saiu ruim: não guarda nada. Usar só na main.
final class LyricFollower: ObservableObject {
    static let shared = LyricFollower()
    enum Status: Equatable { case idle, listening, needsLanguage(String), downloading(String) }
    @Published private(set) var status = Status.idle
    /// O começo já guardado de uma música incompleta, enquanto ela passa por ele. Ouvindo pela primeira vez fica nil: ao
    /// vivo o destaque chegava atrasado e errava mais, então a letra só acompanha depois de pronta.
    struct Shown: Equatable { let lines: [LyricLine]; var current: Int }
    @Published private(set) var shown: Shown?
    var listening: Bool { status == .listening }
    /// O que já foi ouvido de uma música sem letra, para a pessoa ver a letra nascendo. Chega uns segundos atrasado.
    @Published private(set) var draft: [String] = []
    private var draftKey: TrackKey?
    private func clearDraft() { draftKey = nil; if !draft.isEmpty { draft = [] } }

    /// A pessoa apagou a letra desta música: para de ouvir e esquece o começo guardado.
    func drop() {
        session?.cancel(); session = nil; part = nil; partKey = nil; preparing = nil; doubt = nil
        if shown != nil { shown = nil }
        clearDraft(); schedule(); setStatus(.idle)
    }

    /// A pessoa colou a letra da música que está tocando. Se ela já vinha sendo ouvida desde o começo, aproveita.
    func swap(_ lines: [String], for key: TrackKey) {
        guard let s = session, s.key == key, part == nil else { drop(); return }
        s.swap(lines); clearDraft()
        Task { @MainActor in
            guard let l = await Self.locale(for: lines), l.language.languageCode != s.locale.language.languageCode, self.session === s else { return }
            self.drop()                     // vinha ouvindo em outro idioma: não serve
        }
    }
    /// Encaixa a letra nos tempos já guardados desta música, sem ouvir de novo. nil = não combina com o que foi ouvido.
    static func fit(_ lines: [String], to old: [LyricLine], duration: Double) -> [LyricLine]? {
        var a = LyricAligner(lines: lines)
        for (i, l) in old.enumerated() where l.text != "♪" {
            let ws = l.text.split(separator: " "), n = Double(max(l.text.count, 1)), t = l.time ?? 0
            let span = min((i + 1 < old.count ? old[i + 1].time ?? duration : duration) - t, max(1, n * 0.09))
            var c = 0.0, hs: [LyricAligner.Heard] = []
            for w in ws { for x in LyricAligner.split(String(w)) { hs.append(.init(word: x, time: t + span * c / n)) }; c += Double(w.count) + 1 }
            a.add(hs)
        }
        let t = a.timeline()
        guard t.trusted else { return nil }
        return FollowSession.sungLines(t, until: duration, given: true).map { $0.line(lines) }
    }

    /// Só vale ouvir desde o começo, ou de onde a parte guardada termina.
    private static let startLimit = 15.0
    /// Quanto falta para o fim e já conta como ouvida inteira (o crossfade dos players come até 12 s).
    private static let endSlack = 12.0

    /// A partir daqui (fração da música) vale guardar o começo.
    private static let enough = 0.65
    /// Os últimos segundos antes de parar ainda não estão firmes: ficam para a próxima vez.
    private static let tail = 5.0

    private var session: FollowSession?
    private var part: Part?, partKey: TrackKey?, partLyrics: [String] = []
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
        let wanted = prefs.lyricFollow && prefs.onlineLyrics && p.hasTrack && !p.isVideo && !l.checking && !l.synced && (l.available || l.unwritten) && (60...900).contains(p.duration)
        let key = TrackKey(title: p.title, artist: p.artist, album: p.album, duration: p.duration), pos = p.position()
        if let d = draftKey, d != key { clearDraft() }
        if session != nil, !wanted { Self.log("para: não quer mais; faixa \(p.hasTrack) letra \(l.available) sinc \(l.synced) dur \(p.duration)") }
        guard wanted else { end(); part = nil; if shown != nil { shown = nil }; partKey = nil; schedule(); setStatus(.idle); return }
        if session != nil, !relaxed { end() }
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
        let lines = l.lines.map(\.text), bundle = p.sourceBundleID
        if partKey != key || partLyrics != lines { part = LearnedLyrics.shared.part(for: key, of: lines); partKey = key; partLyrics = lines }
        schedule(); show()
        guard p.isPlaying, relaxed, canStart(at: pos), preparing != key, !LearnedLyrics.shared.gaveUp(on: key) else {
            if status == .listening { setStatus(.idle) }
            return
        }
        preparing = key
        let title = p.title, album = p.album, tries = LearnedLyrics.shared.failures(on: key)
        Task { @MainActor in
            let locale = lines.isEmpty ? await Self.guess(for: [title, album].joined(separator: ". "), attempt: tries) : await Self.locale(for: lines)
            let ready = if let locale { await Self.installed(locale) } else { false }
            guard self.preparing == key else { return }
            self.preparing = nil
            guard let locale else { return }
            guard ready else { self.missing = locale; self.setStatus(.needsLanguage(Self.name(locale))); return }
            // confere de novo: a música pode ter mudado enquanto isso
            let p = NowPlayingService.shared, l = LyricsService.shared
            guard self.session == nil, p.isPlaying, l.available || l.unwritten, !l.synced, l.lines.map(\.text) == lines, self.canStart(at: p.position() - 3),
                  TrackKey(title: p.title, artist: p.artist, album: p.album, duration: p.duration) == key else { return }
            let s = FollowSession(key: key, lines: lines, locale: locale, bundle: bundle, given: LearnedLyrics.shared.given(for: key) != nil)
            if lines.isEmpty {
                self.draftKey = key; self.draft = self.part?.items.map { $0.text([]) } ?? []
                s.onText = { [weak self, weak s] new in
                    guard let self, let s, self.session === s else { return }
                    withAnimation(.easeOut(duration: 0.4)) { self.draft += new }
                }
            }
            self.session = s
            s.anchor(p.position(), playing: true)
            self.setStatus(.listening)
            Self.log("começa em \(p.position())")
            self.schedule()
        }
    }

    func outputChanged() { session?.outputChanged() }

    private func canStart(at pos: Double) -> Bool {
        guard let u = part?.until else { return pos < Self.startLimit }
        return (u - 15 ... u - 3).contains(pos)
    }
    /// O relógio só existe enquanto há o que acompanhar: ouvindo, ou mostrando o começo guardado (aí precisa ser mais fino).
    private func schedule() {
        let every: Double? = part != nil && NowPlayingService.shared.isPlaying ? 0.25 : session != nil ? 1 : nil
        guard timer?.timeInterval != every else { return }
        timer?.invalidate(); timer = nil
        guard let every else { return }
        let t = Timer(timeInterval: every, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = every * 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    /// Depois do começo guardado volta a letra comum: o resto ainda está sendo ouvido.
    private func show() {
        let pos = NowPlayingService.shared.position() + 0.15
        guard let part, !part.items.isEmpty, pos < part.until else { if shown != nil { shown = nil }; return }
        let i = part.items.lastIndex { $0.time <= pos } ?? -1
        guard shown?.current != i else { return }
        Self.log("mostra \(i) em \(pos)")
        if shown == nil { shown = Shown(lines: part.items.map { $0.line(partLyrics) }, current: i) } else { withAnimation(.easeOut(duration: 0.3)) { shown?.current = i } }
    }

    private func tick() {
        if part != nil {
            show()
            if session == nil, preparing == nil, canStart(at: NowPlayingService.shared.position()) { update() }
        }
        guard let s = session else { return }
        if s.position() >= s.key.duration - 2 { end(); setStatus(.idle); return }
        s.keepAlive()
        // sem letra na base e ninguém cantou até aqui: deve ser instrumental
        if s.lines.isEmpty, part == nil, s.position() > min(120, max(80, s.key.duration * 0.5)), s.wordCount < 5 {
            session = nil; s.cancel(); clearDraft(); schedule(); LearnedLyrics.shared.fail(s.key); setStatus(.idle); Self.log("sem voz"); return
        }
        if doubt != nil { update() }
    }

    private func end() {
        preparing = nil; doubt = nil
        guard let s = session else { return }
        session = nil; schedule()
        let key = s.key, pos = s.position(), whole = pos >= key.duration - Self.endSlack, before = partKey == key ? part : nil
        // incompleta só vale a partir de 65%, e se acrescenta algo ao que já havia
        guard whole || pos >= max(key.duration * Self.enough, (before?.until ?? 0) + 20) else { s.cancel(); clearDraft(); Self.log("descartada em \(pos)"); return }
        let until = whole ? key.duration : pos - Self.tail
        s.finish(until: until, whole: whole, resumed: before != nil) { [weak self] sung, heard in
            defer { if self?.draftKey == key { self?.clearDraft() } }      // só depois de a letra pronta entrar no lugar
            Self.log("fim em \(pos): inteira \(whole), aproveitou \(sung != nil), ouviu \(heard)")
            guard let sung else { if whole, heard { LearnedLyrics.shared.fail(key); LyricsService.shared.checkFit() }; return }       // ouviu, mas não deu para confiar
            let all = before?.joined(sung) ?? sung
            if whole {
                let lines = all.map { $0.line(s.lines) }
                LearnedLyrics.shared.save(lines, for: key); LyricsService.shared.learned(lines, for: key)
            } else { LearnedLyrics.shared.save(part: Part(items: all, until: until), of: s.lines, for: key) }
            self?.partKey = nil                     // relê do disco na próxima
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
    private static let countries = ["pt": "pt-BR", "en": "en-US", "es": "es-ES", "fr": "fr-FR", "de": "de-DE", "it": "it-IT"]
    static func locale(for lines: [String]) async -> Locale? {
        let r = NLLanguageRecognizer(); r.processString(lines.joined(separator: "\n"))
        guard let code = r.dominantLanguage?.rawValue else { return nil }
        // preferidos do reconhecedor quando a letra só diz a língua, não o país
        let id = countries[code] ?? code
        return await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id))
    }
    /// Sem letra para dizer a língua: tenta pelo título, depois as do Mac e as mais comuns, só entre as já instaladas.
    /// Se a primeira não der certo, a próxima vez tenta a seguinte.
    static func guess(for title: String, attempt: Int) async -> Locale? {
        let r = NLLanguageRecognizer(); r.processString(title)
        let sure = r.languageHypotheses(withMaximum: 1).first { $0.value > 0.8 }.map { [$0.key.rawValue] } ?? []
        var out: [Locale] = []
        for id in sure + Locale.preferredLanguages + ["pt", "en", "es"] {
            let code = Locale(identifier: id).language.languageCode?.identifier ?? id
            guard let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: countries[code] ?? id)), await installed(l),
                  !out.contains(where: { $0.language.languageCode == l.language.languageCode }) else { continue }
            out.append(l)
        }
        return attempt < out.count ? out[attempt] : nil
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
    private(set) var lines: [String]
    let locale: Locale
    /// A letra foi colada pela pessoa: completa, então nada do que se ouve fora dela entra.
    private var given = false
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

    init(key: TrackKey, lines: [String], locale: Locale, bundle: String, mute: Bool = false, given: Bool = false) {
        self.given = given; self.key = key; self.lines = lines; self.locale = locale
        aligner = LyricAligner(lines: lines)
        tap = PlayerTap(bundle: bundle, mute: mute) { [weak self] b in
            guard let self else { return }
            let pos = self.position()
            self.work.async { self.feed(b, at: pos) }
        }
        setup = Task(priority: .utility) { await self.prepare() }
    }

    /// A pessoa colou a letra no meio da escuta: recasa com ela tudo o que já foi ouvido.
    func swap(_ new: [String]) {
        work.sync { lines = new; given = true; var a = LyricAligner(lines: new); a.add(aligner.heard); aligner = a }
    }

    private var words = 0
    var onText: (([String]) -> Void)?          // na main; só em música sem letra
    var wordCount: Int { lock.withLock { words } }
    func position() -> Double { lock.withLock { at + (playing ? Date().timeIntervalSince(since) : 0) } }
    func anchor(_ pos: Double, playing p: Bool) {
        let changed = lock.withLock { () -> Bool in let c = playing != p; at = pos; since = Date(); playing = p; return c }
        if changed { p ? tap.start() : tap.stop() }
    }
    /// O player pode demorar a abrir o som: tenta de novo.
    func keepAlive() { if lock.withLock({ playing }) { tap.start() } }
    func outputChanged() { tap.restart() }

    private func prepare() async {
        let t = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange, .transcriptionConfidence])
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
            do { for try await r in t.results { self?.got(r.text) } } catch {}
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

    private func got(_ text: AttributedString) {
        work.async {
            var hs: [LyricAligner.Heard] = []
            for r in text.runs {
                guard let range = r.audioTimeRange else { continue }
                let ws = String(text[r.range].characters).split(whereSeparator: \.isWhitespace).flatMap { raw in
                    LyricAligner.split(String(raw)).enumerated().map { ($1, $0 == 0 ? String(raw) : "") }
                }
                for (i, w) in ws.enumerated() {
                    hs.append(.init(word: w.0, time: range.start.seconds + range.duration.seconds * Double(i) / Double(ws.count) + self.offset,
                                    raw: w.1, confidence: r.transcriptionConfidence ?? 1))
                }
            }
            self.aligner.add(hs)
            self.lock.withLock { self.words += hs.count }
            guard self.lines.isEmpty, !self.over else { return }
            let new = LyricAligner.draft(hs)
            if !new.isEmpty { DispatchQueue.main.async { self.onText?(new) } }
            LyricFollower.log("F " + hs.map { String(format: "%@@%.2f@%.2f@%@", $0.word, $0.time, $0.confidence, $0.raw) }.joined(separator: " "))
        }
    }

    /// O que saiu escrito está mesmo no idioma que o reconhecedor esperava? No errado, ele escreve parecido com o que ouviu.
    private func speaks(_ t: LyricAligner.Timeline) -> Bool {
        let r = NLLanguageRecognizer(); r.processString(t.sung.compactMap(\.said).joined(separator: "\n"))
        return r.dominantLanguage.map { Locale(identifier: $0.rawValue).language.languageCode == locale.language.languageCode } ?? true
    }

    /// A letra como foi cantada: repetições e ordem do cantor. "♪" onde passa muito tempo sem letra (instrumental,
    /// improviso), para a linha anterior não ficar presa na tela.
    static func sungLines(_ t: LyricAligner.Timeline, until: Double, given: Bool = false) -> [SungLine] {
        let sung = t.sung.filter { $0.start < until && !(given && $0.said != nil) }
        var out: [SungLine] = []
        for (i, s) in sung.enumerated() {
            out.append(SungLine(index: s.line, time: s.start, said: s.said))
            let next = i + 1 < sung.count ? sung[i + 1].start : until
            if s.heard, next - s.end >= 9 { out.append(SungLine(index: -1, time: s.end + 2.5)) }
        }
        return out
    }

    private func close() { tap.stop(); work.async { self.over = true; self.input?.finish(); self.input = nil } }

    func cancel() {
        close()
        Task { await setup?.value; await analyzer?.cancelAndFinishNow(); results?.cancel() }
    }
    /// `done(linhas, ouviu)` na main: linhas = nil quando não dá para confiar no resultado. `resumed`: ouviu só o resto
    /// de uma música já começada antes; esse resto pode ser só instrumental, sem palavra nenhuma.
    func finish(until: Double, whole: Bool, resumed: Bool, _ done: @escaping ([SungLine]?, Bool) -> Void) {
        close()
        Task(priority: .utility) {
            await setup?.value
            try? await analyzer?.finalizeAndFinishThroughEndOfInput()
            await results?.value
            work.async {
                let t = self.aligner.timeline(), heard = self.aligner.heard.count >= 20
                LyricFollower.log(String(format: "linhas %d, palavras %.2f, na letra %.2f, coberta %.2f, confiança %.2f", t.lines, t.words, t.known, t.covered, t.confidence))
                let good = self.lines.isEmpty ? t.transcribed(atLeast: resumed ? 1 : 8) && self.speaks(t) || resumed && whole && self.aligner.heard.count < 10
                    : self.given && !resumed ? t.trusted : resumed ? (self.given ? t.trusted : t.clear) || whole && self.aligner.heard.count < 10 : whole ? t.reliable : t.clear && t.lines >= 6
                let ls = good ? Self.sungLines(t, until: until, given: self.given) : nil
                DispatchQueue.main.async { done(ls, heard) }
            }
        }
    }
}
