import AppKit

/// Testes da letra que acompanha a música, sem abrir o app:
/// `--test-aligner eventos letra saída`: refaz o alinhamento com palavras já ouvidas ("F palavra@tempo …" por linha).
/// `--test-discard S`: aos S segundos apaga a letra feita pelo app e 5 s depois libera criar de novo; `--test-asking` abre a pergunta.
/// `--test-editor letra.json`: corrige uma cópia da letra pelo modelo e diz o que mudou (usar com NF_LYRICS_DIR).
/// `--test-match`: a mesma música em players diferentes usa a mesma letra (pasta temporária própria).
/// `--test-switch S`: aos S segundos troca entre a letra da pessoa e a da internet.
/// `--test-edit S`: aos S segundos abre a correção na tela cheia e usa cliques e teclas de verdade, só dentro da janela do app.
/// `--test-paste A B arquivo`: abre a tela de colar a letra aos A s e usa o texto do arquivo aos B s.
/// `--test-follow bundle letra idioma duração saída`: ouve de verdade um app que comece a tocar agora (mudo para quem está perto).
enum FollowTest {
    static func runIfAsked() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--test-discard"), i + 1 < a.count, let t = Double(a[i + 1]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { LyricsService.shared.discardOwn() }
            DispatchQueue.main.asyncAfter(deadline: .now() + t + 5) { LyricsService.shared.allowOwn() }
        }
        if a.contains("--test-match") { match() }
        if let i = a.firstIndex(of: "--test-switch"), i + 1 < a.count, let t = Double(a[i + 1]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { LyricsService.shared.switchVersion(); print("troca: minha", LyricsService.shared.own, "tem outra", LyricsService.shared.hasOther); fflush(stdout) }
        }
        if let i = a.firstIndex(of: "--test-editor"), i + 1 < a.count { editor(a[i + 1]) }
        if let i = a.firstIndex(of: "--test-edit"), i + 1 < a.count, let t = Double(a[i + 1]) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { typing() } }
        if let i = a.firstIndex(of: "--test-paste"), i + 3 < a.count, let t = Double(a[i + 1]), let u = Double(a[i + 2]) {
            let text = lines(a[i + 3]).joined(separator: "\n")
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { LyricsService.shared.paste(); if LyricsEditor.shared.active, !LyricsEditor.shared.pasting { LyricsEditor.shared.pasteInstead() }; LyricsEditor.shared.draft = text }
            DispatchQueue.main.asyncAfter(deadline: .now() + u) { LyricsEditor.shared.usePasted(); print("colar: aberto", LyricsEditor.shared.active, "não combina", LyricsEditor.shared.mismatch); fflush(stdout) }
        }
        if let i = a.firstIndex(of: "--test-aligner"), i + 3 < a.count { align(a[i + 1], a[i + 2], a[i + 3]) }
        if let i = a.firstIndex(of: "--test-follow"), i + 5 < a.count { follow(a[i + 1], a[i + 2], a[i + 3], Double(a[i + 4]) ?? 30, a[i + 5]) }
    }
    private static func lines(_ f: String) -> [String] { ((try? String(contentsOfFile: f, encoding: .utf8)) ?? "").components(separatedBy: "\n") }

    private static func align(_ events: String, _ lyrics: String, _ out: String) -> Never {
        var al = LyricAligner(lines: lines(lyrics)); let t0 = Date()
        for l in lines(events) where l.count > 2 {
            let hs = l.dropFirst(2).split(separator: " ").compactMap { w -> LyricAligner.Heard? in
                let p = w.split(separator: "@", omittingEmptySubsequences: false).map(String.init)
                return p.count < 2 ? nil : .init(word: p[0], time: Double(p[1])!, raw: p.count > 3 ? p[3] : p[0], confidence: p.count > 2 ? Double(p[2])! : 1) }
            if l.hasPrefix("F") { al.add(hs) }
        }
        report(al.timeline(), "alinhamento em \(String(format: "%.2f", Date().timeIntervalSince(t0))) s", out)
    }
    private static func follow(_ bundle: String, _ lyrics: String, _ lang: String, _ duration: Double, _ out: String) -> Never {
        let ls = lines(lyrics).allSatisfy(\.isEmpty) ? [] : lines(lyrics), t0 = Date(); var log = ""
        let s = FollowSession(key: TrackKey(title: "teste", artist: "", album: "", duration: duration), lines: ls, locale: Locale(identifier: lang), bundle: bundle, mute: true)
        s.anchor(0, playing: true)
        let t = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in s.keepAlive() }
        RunLoop.main.run(until: t0.addingTimeInterval(duration)); t.invalidate()
        s.finish(until: duration, whole: true, resumed: false) { sung, heard in
            let r = sung?.map { $0.line(ls) }
            log += "ouviu \(heard), guardaria \(r != nil)\n" + (r ?? []).map { String(format: "%.2f %@%@", $0.time ?? 0, $0.guessed ? "~" : "", $0.text) }.joined(separator: "\n") + "\n"
            try? log.write(toFile: out, atomically: true, encoding: .utf8); exit(0)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(20)); try? (log + "não terminou\n").write(toFile: out, atomically: true, encoding: .utf8); exit(1)
    }
    private static func match() -> Never {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nf-match-\(UUID().uuidString)")
        let store = LearnedLyrics(dir: dir), c = 4 + SpotifyCut.extra
        var bad = 0
        func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "ERRO", what); if !ok { bad += 1 } }
        func key(_ t: String, _ a: String, _ d: Double, _ cut: Double? = nil, album: String = "") -> TrackKey { TrackKey(title: t, artist: a, album: album, duration: d, cut: cut) }
        func line(_ s: String) -> [LyricLine] { [LyricLine(time: 1, text: s)] }
        let t = "Trapos de Imundícia", all = "Washington Dod, Rodrigo Siqueira, Dom Reality"
        store.save(line("app"), for: key(t, all, 414.916, c, album: t))
        let read = { (k: TrackKey) in store.lines(for: k)?.first?.text }
        check("feita no app do Spotify, tocada na web", read(key(t, all, 419.027301, album: t)) == "app")
        check("no Apple Music", read(key(t, "Washington Dod, Rodrigo Siqueira & Dom Reality", 418.983, album: t + " - Single")) == "app")
        check("no Deezer, só o 1º artista", read(key(t, "Washington Dod", 419)) == "app")
        check("artistas em outra ordem", read(key(t, "Rodrigo Siqueira, Washington Dod", 419)) == "app")
        check("no app com crossfade desligado", read(key(t, all, 418.983, 0)) == "app")
        check("no app com crossfade de 9 s", read(key(t, all, 409.916, 9 + SpotifyCut.extra)) == "app")
        check("outra duração não vale", read(key(t, all, 425.6)) == nil && read(key(t, all, 380)) == nil)
        check("outra versão não vale", read(key(t + " (Ao Vivo)", all, 419)) == nil && read(key(t, "Outro", 419)) == nil)
        store.save(line("web"), for: key("Outra", "A e B", 200))
        check("feita na web, tocada no app", read(key("Outra", "A, B", 195.933, c)) == "web")
        check("feita na web, em outro serviço a 6 s: não", read(key("Outra", "A, B", 206)) == nil)
        store.save(line("curta"), for: key("Versões", "A", 180)); store.save(line("longa"), for: key("Versões", "A", 190))
        check("duas versões guardadas", read(key("Versões", "A", 180.4)) == "curta" && read(key("Versões", "A", 185.933, c)) == "longa")
        store.save(line("nova"), for: key("Versões", "A", 190)); check("salvar uma não apaga a outra", read(key("Versões", "A", 180)) == "curta" && read(key("Versões", "A", 190)) == "nova")
        store.choose(mine: true, for: key("Versões", "A", 190)); store.save(line("de novo"), for: key("Versões", "A", 190))
        check("a escolha continua ao salvar", store.choice(for: key("Versões", "A", 190)) == true && store.choice(for: key("Versões", "A", 180)) == nil)
        store.forget(key("Versões", "A", 190)); check("esquecer só uma", read(key("Versões", "A", 180)) == "curta" && read(key("Versões", "A", 190)) == nil)
        check("crossfade nas preferências", SpotifyCut.parse("a=1\naudio.crossfade_v2=true\naudio.crossfade.time_v2=4000\n") == c && SpotifyCut.parse("audio.crossfade_v2=false\naudio.crossfade.time_v2=4000") == 0)
        check("álbum = música, sem álbum = vídeo", WebMusic.isMusic(title: "x", artist: "y", album: "z") && !WebMusic.isMusic(title: "x", artist: "y", album: ""))
        let tabs = [("https://www.youtube.com/watch?v=1", "Clipe X - YouTube"), ("https://music.youtube.com/watch?v=2", "Canção Y | YouTube Music"), ("https://evil.com/?open.spotify.com", "Z")]
        check("aba", !WebMusic.belongs(tabs, to: "Clipe X") && WebMusic.belongs(tabs, to: "Canção Y") && !WebMusic.belongs(tabs, to: "Z"))
        try? FileManager.default.removeItem(at: dir)
        print(bad == 0 ? "tudo certo" : "\(bad) erros"); exit(bad == 0 ? 0 : 1)
    }
    private static func editor(_ file: String) -> Never {
        let all = (try? Data(contentsOf: URL(fileURLWithPath: file))).flatMap { try? JSONDecoder().decode([LearnedLyrics.Entry].self, from: $0) } ?? []
        guard let x = all.first(where: \.valid) else { print("sem letra"); exit(1) }
        let k = TrackKey(title: "Correção", artist: "Teste", album: "", duration: x.duration), e = LyricsEditor.shared, store = LearnedLyrics.shared
        func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "ERRO", what) }
        store.save(x.lines.indices.map { LyricLine(time: x.times[$0], text: x.lines[$0], guessed: true) }, for: k)
        let before = store.lines(for: k)!
        e.open(before, track: k, title: "Correção")
        check("abre sem mudanças", e.active && !e.changed && !e.canSave)
        let bad = e.rows.first { $0.text.hasSuffix("bça") }!.id, good = "O que são meus trapos de imundícia"
        e.set(bad, good); e.commit()
        for r in e.similar?.rows ?? [] { print("     parecido", r.on ? "[x]" : "[ ]", e.text(r.id)) }
        let marked = e.similar?.rows.filter(\.on).count ?? 0
        e.fixSimilar()
        check("troca os \(marked) marcados", e.rows.filter { $0.text == good }.count == marked + 1)
        check("tempos iguais", e.rows.map(\.time) == before.map { $0.time! })
        e.undoLast(); check("desfazer", e.rows.filter { $0.text == good }.count == 1)
        let long = e.rows.first { $0.text.hasPrefix("Tentei") }!, n = e.split(long.id, at: 20)!
        check("divide: \(e.text(long.id)) | \(e.text(n))", e.rows.map(\.time) == e.rows.map(\.time).sorted() && e.rows.count == before.count + 1)
        e.shift(n, 100); check("meio segundo não passa do vizinho", e.rows.map(\.time) == e.rows.map(\.time).sorted())
        e.join(long.id); check("junta de volta", e.text(long.id) == long.text && e.rows.count == before.count)
        e.remove(e.rows[0].id); e.set(e.rows[0].id, "  "); e.set(e.rows[1].id, "  novo   verso ")
        e.save(); if e.active { e.skipSimilar() }
        let after = store.lines(for: k)!
        check("salva sem o vazio e fecha", !e.active && after.count == before.count - 2 && after[0].text == "novo verso")
        check("corrigido sem itálico, resto com", !after[0].guessed && after.filter(\.guessed).count > 40)
        store.save([LyricLine(time: 1, text: "outra")], for: k)
        check("o app não troca a corrigida", store.isEdited(k) && store.lines(for: k)! == after)
        store.reject(k); check("apagar ainda funciona", store.isRejected(k) && store.lines(for: k) == nil)
        exit(0)
    }
    /// Eventos entregues direto à janela: não mexe no mouse, no teclado nem no foco de quem usa o Mac.
    private static func typing() {
        LyricsService.shared.edit()
        guard let w = NSApp.windows.first(where: { $0.windowNumber == FullscreenPlayer.shared.number }) else { print("sem janela"); return }
        func after(_ d: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + d, execute: f) }
        func fields(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { [$0] } ?? v.subviews.flatMap(fields) }
        func key(_ s: String, _ code: UInt16) {
            for t in [NSEvent.EventType.keyDown, .keyUp] {
                w.sendEvent(NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                             context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!)
            }
        }
        func click(_ p: NSPoint) {
            func e(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
            NSApp.postEvent(e(.leftMouseUp), atStart: false); w.sendEvent(e(.leftMouseDown))
        }
        let e = LyricsEditor.shared
        func state(_ s: String) {
            print("editor:", s, "| cursor", FullscreenPlayer.shared.textView.map { "\($0.selectedRange()) em \($0.string)" } ?? "fora", "| versos", e.rows.count, "| parecidos", e.similar?.rows.count ?? 0); fflush(stdout)
        }
        after(1.5) {
            guard let f = fields(w.contentView!).first(where: { $0.stringValue.hasSuffix("planos de notícia") }) else { print("editor: verso fora da tela"); return }
            let r = f.convert(f.bounds, to: nil)
            click(NSPoint(x: r.minX + 95, y: r.midY)); state("clique no verso")
            after(0.6) { state("cursor no meio") }
            after(1.5) { click(NSPoint(x: r.minX + 40, y: r.minY - 15)) }
            after(2) { state("dividir"); e.undoLast(); state("desfazer") }
            after(2.5) { click(NSPoint(x: r.minX + 95, y: r.midY)) }
            after(3) { for c in "xyz" { key(String(c), 7) }; key(" ", 49); state("digitou") }
            after(3.5) { key("\r", 36) }
            after(4) { state("return") }
            after(7) { e.save(); if e.active { e.skipSimilar() } }
            after(7.5) { print("editor: aberto", e.active, "corrigida", LyricsService.shared.corrected); fflush(stdout) }
        }
    }
    private static func report(_ t: LyricAligner.Timeline, _ head: String, _ out: String) -> Never {
        let s = String(format: "%@\nlinhas %d, palavras %.2f, conhecido %.2f, coberto %.2f, confiável %@\n", head, t.lines, t.words, t.known, t.covered, "\(t.reliable)")
            + t.sung.map { String(format: "%d %.2f %d %@\n", $0.line, $0.start, $0.heard ? 1 : 0, $0.said ?? "") }.joined()
        try? s.write(toFile: out, atomically: true, encoding: .utf8); exit(0)
    }
}
