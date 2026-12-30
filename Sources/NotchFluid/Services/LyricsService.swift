import Foundation
import SwiftUI

/// Uma linha da letra (sincronizada: `time` em segundos; letra simples: time = nil).
struct LyricLine: Equatable {
    let time: Double?, text: String
    var guessed = false          // escrita pelo reconhecedor, fora da letra original: aparece mais discreta
}

/// Busca letras na LRCLIB (lrclib.net — base aberta, gratuita, sem chave). Envia só título/artista/álbum/duração.
/// Ordem: busca exata (/api/get) → busca aberta (/api/search) escolhendo a duração mais próxima. Se só houver letra
/// comum, vale a que o app já sincronizou ouvindo (`LearnedLyrics`), feita em qualquer player. Se a mesma gravação ganhar
/// uma sincronizada na LRCLIB, ela tem preferência, e a pessoa pode ficar com a dela (`switchVersion`).
final class LyricsService: ObservableObject {
    static let shared = LyricsService()
    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var synced = false
    @Published private(set) var loading = false
    var available: Bool { !lines.isEmpty }
    /// A base respondeu e não tem letra nenhuma desta música (nem diz que é instrumental): o app pode criar uma ouvindo.
    private(set) var unwritten = false
    /// A letra na tela foi feita pelo app (dá para apagar) / a pessoa apagou a desta música (dá para pedir de novo).
    @Published private(set) var own = false
    @Published private(set) var declined = false
    /// A letra do app na tela foi corrigida à mão.
    @Published private(set) var corrected = false
    /// A letra na tela foi colada pela pessoa / ainda falta sincronizar / o app ouviu e não conseguiu encaixar.
    @Published private(set) var pasted = false
    @Published private(set) var waiting = false
    @Published private(set) var unfit = false
    /// Esta música tem as duas, a da pessoa e a sincronizada da internet: dá para trocar.
    @Published private(set) var hasOther = false
    /// A música ou a duração acabou de mudar e a resposta certa ainda não chegou (a letra na tela pode ser provisória).
    private(set) var checking = false

    private var currentKey = "", currentTrack = TrackKey(title: "", artist: "", album: "", duration: 0), lengthChanges = 0
    private var cache: [String: ([LyricLine], Bool)] = [:], unwrittenKeys = Set<String>(), ownKeys = Set<String>()
    private var others: [String: [LyricLine]] = [:]      // a sincronizada que não está na tela
    private var task: URLSessionDataTask?, late: DispatchWorkItem?

    func update(title: String, artist: String, album: String, duration: Double, cut: Double? = nil) {
        let name = "\(title)|\(artist)"
        // a duração separa versões com o mesmo nome; transmissões ao vivo mudam a duração o tempo todo, por isso o limite
        let same = currentKey.hasPrefix(name + "|"), track = TrackKey(title: title, artist: artist, album: album, duration: duration, cut: cut)
        // o navegador pode mandar o álbum depois do nome, e ele também diz a versão (ao vivo, acústico)
        if same { guard duration > 0, abs(duration - currentTrack.duration) > 3 || track.base != currentTrack.base, lengthChanges < 3 else { return }; lengthChanges += 1 } else { lengthChanges = 0 }
        let key = "\(name)|\(Int(duration.rounded()))|\(track.base)"
        // na troca, o player manda o nome novo com a duração da música anterior e só corrige cerca de 1 s depois
        let stale = !same && duration > 0 && !currentKey.isEmpty && duration == currentTrack.duration
        currentKey = key; currentTrack = track; unwritten = false; checking = false
        task?.cancel(); late?.cancel()
        guard !title.isEmpty, Prefs.shared.onlineLyrics else { loading = false; set([], false); return }
        if let c = cache[key] { unwritten = c.0.isEmpty && unwrittenKeys.contains(key); set(c.0, c.1); return }
        if CommandLine.arguments.contains("--no-lyrics") { set([], false); return }      // teste: música sem letra
        checking = true
        // só corrigiu a duração: a letra que já está na tela fica até a resposta, para o painel não ir e voltar
        if !same || lines.isEmpty { loading = true; set([], false) }
        let go = { [weak self] in guard let self else { return }; self.fetch(key, track, title: title, artist: artist, album: album, duration: track.span.full) }
        guard stale else { go(); return }
        let w = DispatchWorkItem(block: go)
        late = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }

    private func fetch(_ key: String, _ track: TrackKey, title: String, artist: String, album: String, duration: Double) {
        fetchExact(title: title, artist: artist, album: album, duration: duration) { [weak self] res, instrumental in
            if let res, res.1 { self?.finish(key, track, res, sure: true); return }
            // só letra comum: outra entrada da mesma versão pode ter a sincronizada
            self?.fetchSearch(title: title, artist: artist, duration: duration, of: track, exactly: res != nil) { found, none, sure in
                self?.finish(key, track, found ?? res ?? ([], false), sure: sure, unwritten: none && res == nil && !instrumental)
            }
        }
    }

    /// Ligou ou desligou a busca de letras nos Ajustes: esquece a atual e tenta de novo.
    func reset() {
        currentKey = ""
        let p = NowPlayingService.shared
        update(title: p.title, artist: p.artist, album: p.album, duration: p.duration, cut: p.cut)
    }

    /// As letras guardadas foram apagadas.
    func reload() { cache = [:]; ownKeys = []; others = [:]; reset() }

    /// Apaga a letra que o app fez para a música atual; volta a comum, se houver.
    func discardOwn() {
        LearnedLyrics.shared.reject(currentTrack); LyricFollower.shared.drop()
        cache[currentKey] = nil; ownKeys.remove(currentKey); others[currentKey] = nil; reset()
    }
    /// Troca entre a letra da pessoa e a sincronizada da internet; a escolha fica guardada para esta música.
    func switchVersion() {
        guard let other = others[currentKey], synced else { return }
        LearnedLyrics.shared.choose(mine: !own, for: currentTrack)
        if own { ownKeys.remove(currentKey) } else { ownKeys.insert(currentKey) }
        others[currentKey] = lines; cache[currentKey] = (other, true); set(other, true)
    }
    /// Abre a correção da letra que o app fez para a música atual.
    func edit() { if own { LyricsEditor.shared.open(lines, track: currentTrack, title: NowPlayingService.shared.title) } }
    /// Letra corrigida à mão, mesmo que outra música já esteja tocando.
    func correct(_ lines: [LyricLine], for track: TrackKey) {
        LearnedLyrics.shared.save(lines, for: track, edited: true)
        cache = [:]
        if track == currentTrack { task?.cancel(); late?.cancel(); checking = false; loading = false; cache[currentKey] = (lines, true); ownKeys.insert(currentKey); set(lines, true) }
    }
    func checkFit() { let u = waiting && LearnedLyrics.shared.gaveUp(on: currentTrack); if unfit != u { unfit = u } }

    // MARK: letra colada

    var canPaste: Bool { let p = NowPlayingService.shared; return p.hasTrack && !p.isVideo && currentTrack.duration > 0 && Prefs.shared.onlineLyrics && !loading && (!synced || own) }
    func paste() {
        guard canPaste else { return }
        LyricsEditor.shared.openPaste(waiting ? LearnedLyrics.shared.given(for: currentTrack)?.joined(separator: "\n") ?? "" : "", track: currentTrack, title: NowPlayingService.shared.title)
    }
    enum Pasted { case synced, waiting, mismatch }
    /// Já ouvida antes: sincroniza na hora. Senão, na escuta em curso ou na próxima. `force`: usa mesmo sem combinar com o que foi ouvido.
    func add(_ text: String, for track: TrackKey, force: Bool = false) -> Pasted {
        let (new, timed) = Self.read(text)
        if timed { correct(new, for: track); return .synced }
        let lines = new.map(\.text), store = LearnedLyrics.shared, old = store.lines(for: track)
        let fit = old.flatMap { LyricFollower.fit(lines, to: $0, duration: track.duration) }
        if old != nil, fit == nil, !force { return .mismatch }
        store.give(lines, for: track)
        if let fit { store.save(fit, for: track) }
        cache = [:]
        guard track == currentTrack else { return fit == nil ? .waiting : .synced }
        task?.cancel(); late?.cancel(); checking = false; loading = false; unwritten = false
        if let fit { cache[currentKey] = (fit, true); ownKeys.insert(currentKey); set(fit, true); return .synced }
        LyricFollower.shared.swap(lines, for: track)
        ownKeys.remove(currentKey); cache[currentKey] = (new, false); set(new, false)
        return .waiting
    }
    /// Texto colado → versos. Aceita também o formato LRC, que já traz os tempos.
    static func read(_ text: String) -> (lines: [LyricLine], timed: Bool) {
        let raw = text.components(separatedBy: .newlines).map { String($0.trimmingCharacters(in: .whitespaces).prefix(300)) }
        if raw.filter({ $0.range(of: #"^\[\d+:\d+(\.\d+)?\]"#, options: .regularExpression) != nil }).count >= 4, let r = parse(["syncedLyrics": raw.joined(separator: "\n")]) { return r }
        var out: [String] = []
        for l in raw where !(l.isEmpty && out.last?.isEmpty != false) { out.append(l) }
        if out.last?.isEmpty == true { out.removeLast() }
        return (out.prefix(600).map { LyricLine(time: nil, text: $0) }, false)
    }
    func isPlaying(_ track: TrackKey) -> Bool { track == currentTrack }

    /// Mudou de ideia: pode criar de novo quando a música tocar do começo.
    func allowOwn() { LearnedLyrics.shared.forget(currentTrack); declined = false; LyricFollower.shared.update() }

    /// O app acabou de sincronizar esta letra ouvindo a música.
    func learned(_ lines: [LyricLine], for track: TrackKey) {
        cache = cache.filter { $0.value.1 }                  // relê do disco as que estavam sem tempo
        if track == currentTrack, !synced { unwritten = false; cache[currentKey] = (lines, true); ownKeys.insert(currentKey); set(lines, true) }
    }

    private func finish(_ key: String, _ track: TrackKey, _ found: ([LyricLine], Bool), sure: Bool = false, unwritten none: Bool = false) {
        DispatchQueue.main.async {
            var r = found
            self.ownKeys.remove(key); self.others[key] = nil
            if let l = LearnedLyrics.shared.lines(for: track) {
                // a da internet só passa à frente se for desta gravação (`sure`) e a pessoa não tiver escolhido a dela
                let mine = !r.1 || (LearnedLyrics.shared.choice(for: track) ?? !sure)
                if r.1 { self.others[key] = mine ? r.0 : l }
                if mine { r = (l, true); self.ownKeys.insert(key) }
            }
            // colada e ainda sem tempo: no lugar da comum, mas não de uma sincronizada
            else if !r.1, let g = LearnedLyrics.shared.given(for: track) { r = (g.map { LyricLine(time: nil, text: $0) }, false) }
            self.cache[key] = r
            if none, r.0.isEmpty { self.unwrittenKeys.insert(key) }
            guard key == self.currentKey else { return }
            self.checking = false; self.unwritten = none && r.0.isEmpty
            // com letra, `loading` muda depois: senão "Sem letra" pisca enquanto ela entra
            if r.0.isEmpty { self.loading = false }
            self.set(r.0, r.1)
            if self.loading { self.loading = false }
        }
    }
    private func set(_ l: [LyricLine], _ s: Bool) {
        if lines != l || synced != s {
            LyricFollower.log("letra na tela: \(l.count) linhas, tempo \(s), procurando \(loading)")
            withAnimation(Anim.tab) { lines = l; synced = s }
        }
        let two = s && others[currentKey] != nil
        if hasOther != two { hasOther = two }
        let mine = s && ownKeys.contains(currentKey), no = !s && !checking && LearnedLyrics.shared.isRejected(currentTrack)
        if own != mine { own = mine }
        let fixed = mine && LearnedLyrics.shared.isEdited(currentTrack)
        if corrected != fixed { corrected = fixed }
        let given = (mine || !s && !l.isEmpty) && LearnedLyrics.shared.given(for: currentTrack) != nil
        if pasted != given { pasted = given }
        if waiting != (given && !s) { waiting = given && !s }
        checkFit()
        if declined != no { declined = no }
        LyricFollower.shared.update()
    }

    /// Índice da linha atual para a posição dada (letra sincronizada).
    func index(at position: Double) -> Int? {
        guard synced, !lines.isEmpty else { return nil }
        var lo = 0, hi = lines.count - 1, ans: Int? = nil
        while lo <= hi {
            let mid = (lo + hi) / 2
            if (lines[mid].time ?? 0) <= position + 0.25 { ans = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return ans
    }

    // MARK: rede

    /// `--lyrics-base URL`: servidor falso nos testes.
    private static let base = CommandLine.arguments.firstIndex(of: "--lyrics-base").map { CommandLine.arguments[$0 + 1] } ?? "https://lrclib.net/api/"

    private func request(_ path: String, _ items: [URLQueryItem], _ done: @escaping (_ json: Any?, _ answered: Bool) -> Void) {
        var c = URLComponents(string: Self.base + path)!
        c.queryItems = items
        var req = URLRequest(url: c.url!, timeoutInterval: 8)
        req.setValue("NotchFluid/1.0", forHTTPHeaderField: "User-Agent")
        task = URLSession.shared.dataTask(with: req) { data, resp, _ in
            let code = (resp as? HTTPURLResponse)?.statusCode
            guard let data, code == 200, let o = try? JSONSerialization.jsonObject(with: data) else { done(nil, code == 404); return }
            done(o, true)
        }
        task?.resume()
    }

    private func fetchExact(title: String, artist: String, album: String, duration: Double,
                            _ done: @escaping (_ found: ([LyricLine], Bool)?, _ instrumental: Bool) -> Void) {
        var items = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        request("get", items) { obj, _ in
            let o = obj as? [String: Any]
            done(o.flatMap(Self.parse), o?["instrumental"] as? Bool ?? false)
        }
    }

    /// `exactly`: aceita só letra sincronizada da mesma música, na mesma versão.
    private func fetchSearch(title: String, artist: String, duration: Double, of track: TrackKey, exactly: Bool,
                             _ done: @escaping (_ found: ([LyricLine], Bool)?, _ none: Bool, _ sure: Bool) -> Void) {
        let q = [artist, Self.clean(title)].filter { !$0.isEmpty }.joined(separator: " ")
        request("search", [URLQueryItem(name: "q", value: q)]) { obj, answered in
            let arr = (obj as? [[String: Any]]) ?? []
            // prefere letra sincronizada e duração mais próxima (±15 s quando há duração)
            let best = arr
                .filter { o in
                    guard exactly else { return true }
                    return !(o["syncedLyrics"] as? String ?? "").isEmpty && Self.key(o) == track
                }
                .filter { duration <= 0 || abs((($0["duration"] as? Double) ?? 0) - duration) <= 15 }
                .sorted {
                    let s0 = ($0["syncedLyrics"] as? String) != nil ? 0 : 1, s1 = ($1["syncedLyrics"] as? String) != nil ? 0 : 1
                    if s0 != s1 { return s0 < s1 }
                    return abs((($0["duration"] as? Double) ?? 0) - duration) < abs((($1["duration"] as? Double) ?? 0) - duration)
                }
                .first
            let r = best.flatMap(Self.parse)
            done(r, answered && r == nil && best == nil, r?.1 == true && best.map(Self.key) == track)      // achou, mas é instrumental: não é "sem letra"
        }
    }

    private static func key(_ o: [String: Any]) -> TrackKey {
        let s = { (k: String) in o[k] as? String ?? "" }
        return TrackKey(title: s("trackName"), artist: s("artistName"), album: s("albumName"), duration: o["duration"] as? Double ?? 0)
    }

    /// Tira "(Official Video)", "[Lyrics]", "ft. X", "- Topic" etc. dos títulos de vídeo.
    static func clean(_ t: String) -> String {
        var s = t
        for p in [#"\((?i:[^)]*(official|video|lyric|audio|clipe|visualizer|ao vivo|live)[^)]*)\)"#,
                  #"\[[^\]]*\]"#, #"(?i)\s(ft|feat)\.?\s.*$"#, #"(?i)\s-\s*topic$"#] {
            s = s.replacingOccurrences(of: p, with: "", options: .regularExpression)
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func parse(_ o: [String: Any]) -> ([LyricLine], Bool)? {
        if (o["instrumental"] as? Bool) == true { return nil }
        if let lrc = o["syncedLyrics"] as? String, !lrc.isEmpty {
            var out: [LyricLine] = []
            let re = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:\.\d+)?)\]"#)
            for raw in lrc.split(separator: "\n") {
                let line = String(raw)
                let ms = re.matches(in: line, range: NSRange(line.startIndex..., in: line))
                guard !ms.isEmpty, let last = ms.last, let r = Range(last.range, in: line) else { continue }
                let text = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                for m in ms {
                    let mm = Double(line[Range(m.range(at: 1), in: line)!]) ?? 0
                    let ss = Double(line[Range(m.range(at: 2), in: line)!]) ?? 0
                    out.append(LyricLine(time: mm * 60 + ss, text: text.isEmpty ? "♪" : text))
                }
            }
            out.sort { ($0.time ?? 0) < ($1.time ?? 0) }
            return out.isEmpty ? nil : (out, true)
        }
        if let plain = o["plainLyrics"] as? String, !plain.isEmpty {
            let l = plain.split(separator: "\n", omittingEmptySubsequences: false).map { LyricLine(time: nil, text: String($0)) }
            return (l, false)
        }
        return nil
    }
}
