import Foundation
import CryptoKit

/// Identifica uma música e a versão dela, igual em qualquer serviço: título e artista sem enfeites, tipo de versão
/// (ao vivo, acústico, remix…) e duração.
struct TrackKey: Equatable {
    let base: String, duration: Double
    static let tolerance = 2.0

    init(title: String, artist: String, album: String, duration: Double) {
        var t = title
        let main = Self.mainArtist(artist)
        // "Artista - Música", comum em vídeos
        if let r = t.range(of: " - "), Self.flat(String(t[..<r.lowerBound])).hasPrefix(main), !main.isEmpty { t = String(t[r.upperBound...]) }
        let kinds = Self.kinds(in: title + " " + album)
        t = t.replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s(ft|feat|part)\.?\s.*$"#, with: "", options: .regularExpression)
        if let r = t.range(of: " - ", options: .backwards), !Self.kinds(in: String(t[r.upperBound...]) + " ").isEmpty || Self.flat(String(t[r.upperBound...])).contains("remaster") {
            t = String(t[..<r.lowerBound])
        }
        let name = Self.flat(t)
        base = [name.isEmpty ? Self.flat(title) : name, main, kinds.joined(separator: "+")].joined(separator: "|")
        self.duration = duration
    }
    static func == (a: Self, b: Self) -> Bool { a.base == b.base && a.matches(b.duration) }
    func matches(_ d: Double) -> Bool { abs(duration - d) <= Self.tolerance }

    private static func flat(_ s: String) -> String { LyricAligner.split(s).joined(separator: " ") }
    private static func mainArtist(_ a: String) -> String {
        let first = a.replacingOccurrences(of: #"(?i)\s*(,|;|&|\sfeat\.?\s|\sft\.?\s|\spart\.?\s|\sx\s).*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)(\s-\stopic|vevo)$"#, with: "", options: .regularExpression)
        return flat(first)
    }
    private static let marks: [(String, String)] = [
        ("live", #"\b(ao vivo|live (at|in|from|version|session)|en vivo)\b|\blive$|\(live\b"#), ("acoustic", #"\b(acustic[oa]|acoustic|unplugged)\b"#),
        ("remix", #"\b(remix|mix|edit)\b"#), ("fast", #"\b(sped up|speed|nightcore)\b"#), ("slow", #"\b(slowed|reverb)\b"#),
        ("demo", #"\bdemo\b"#), ("instrumental", #"\b(instrumental|karaoke|playback)\b"#)]
    private static func kinds(in s: String) -> [String] {
        let f = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().trimmingCharacters(in: .whitespaces)
        return marks.filter { f.range(of: $0.1, options: .regularExpression) != nil }.map(\.0)
    }
}

/// Uma linha cantada: qual é na letra original e quando começa. -1 = fora dela: o que foi ouvido (`said`) ou só "♪".
struct SungLine: Equatable {
    let index: Int, time: Double
    var said: String? = nil
    func text(_ lyrics: [String]) -> String { index < 0 ? said ?? "♪" : lyrics[index] }
    func line(_ lyrics: [String]) -> LyricLine { LyricLine(time: time, text: text(lyrics), guessed: index < 0 && said != nil) }
}
/// O começo de uma música que não foi ouvida até o fim.
struct Part {
    var items: [SungLine], until: Double
    /// Emenda o que foi ouvido depois; a escuta recomeça um pouco antes, então a linha da emenda pode vir repetida.
    func joined(_ new: [SungLine]) -> [SungLine] {
        var out = items
        for n in new where n.time >= until - 1 {
            if let l = out.last, l.index == n.index, l.said == n.said, n.index < 0 && n.said == nil || n.time - l.time < 3 { continue }
            out.append(n)
        }
        return out
    }
}

/// Letras que o app sincronizou ouvindo. Guarda só o texto e o segundo de cada linha (uns 2 a 4 KB por música), nunca som.
/// Um arquivo pequeno por música, lido só quando ela toca; passando do limite, saem as que não tocam há mais tempo.
final class LearnedLyrics {
    static let shared = LearnedLyrics()
    struct Entry: Codable { var duration: Double; var lines: [String]; var times: [Double]; var failures: Int; var format: Int? = LearnedLyrics.format
        /// As de formato 2 que deram certo já estão na ordem cantada: valem, para não ouvir a música de novo.
        var valid: Bool { format == LearnedLyrics.format || edited == true || format == 2 && failures == 0 && until == nil && !lines.isEmpty }
        /// `until`: só nas incompletas, até que segundo foi ouvida. `index`: a linha da letra original de cada item (-1 = fora dela).
        var until: Double? = nil, index: [Int]? = nil
        /// Corrigida à mão: vale mais que qualquer outra, nunca é refeita nem sai na limpeza.
        var edited: Bool? = nil
        /// Letra que a pessoa colou. Sem `times`, ainda falta sincronizar; depois, vale como a corrigida.
        var given: [String]? = nil
        var kept: Bool { edited == true || given != nil && until == nil && !times.isEmpty }
    }
    /// 3 = letra completa, na ordem cantada e com o que não estava na original. As da 3.7 (sem formato) são ignoradas e refeitas.
    static let format = 3
    static let limit = 1500, maxFailures = 2
    private static let rejected = 1000

    private let dir: URL
    init(dir: URL? = nil) {
        self.dir = dir ?? ProcessInfo.processInfo.environment["NF_LYRICS_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/NotchFluid/Lyrics")
    }
    private func file(_ k: TrackKey) -> URL {
        let h = SHA256.hash(data: Data(k.base.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(h + ".json")
    }
    private func entries(_ k: TrackKey) -> [Entry] {
        (try? Data(contentsOf: file(k))).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }
    private func closest(_ k: TrackKey) -> Entry? {
        entries(k).filter { $0.valid && k.matches($0.duration) }.min { abs($0.duration - k.duration) < abs($1.duration - k.duration) }
    }

    func lines(for k: TrackKey) -> [LyricLine]? {
        guard k.duration > 0, let e = closest(k), e.until == nil, !e.times.isEmpty, e.times.count == e.lines.count else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file(k).path)      // usada agora: sai por último
        let ix = e.index?.count == e.lines.count ? e.index! : Array(repeating: 0, count: e.lines.count)
        return e.lines.indices.map { LyricLine(time: e.times[$0], text: e.lines[$0], guessed: ix[$0] < 0 && e.lines[$0] != "♪") }
    }
    /// O começo que já foi ouvido, se a música parou antes do fim e a letra original ainda é a mesma.
    func part(for k: TrackKey, of lyrics: [String]) -> Part? {
        guard k.duration > 0, let e = closest(k), let u = e.until, let ix = e.index, ix.count == e.times.count, ix.count == e.lines.count,
              zip(ix, e.lines).allSatisfy({ $0 < 0 || $0 < lyrics.count && lyrics[$0] == $1 }) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file(k).path)
        return Part(items: ix.indices.map { SungLine(index: ix[$0], time: e.times[$0], said: ix[$0] < 0 && e.lines[$0] != "♪" ? e.lines[$0] : nil) }, until: u)
    }
    /// Guarda o que foi ouvido até `until`; na próxima vez o app ouve só o resto. Nunca troca por um pedaço menor.
    func save(part p: Part, of lyrics: [String], for k: TrackKey) {
        let old = closest(k)
        guard old == nil || old!.times.isEmpty || (old!.until ?? .infinity) < p.until else { return }
        put(Entry(duration: k.duration, lines: p.items.map { $0.text(lyrics) }, times: p.items.map { ($0.time * 100).rounded() / 100 },
                  failures: old?.failures ?? 0, until: p.until, index: p.items.map(\.index), given: old?.given), k)
        prune()
    }

    /// Já ouviu até o fim e não deu certo vezes demais.
    func gaveUp(on k: TrackKey) -> Bool { failures(on: k) >= Self.maxFailures }
    func failures(on k: TrackKey) -> Int { closest(k)?.failures ?? 0 }

    func isEdited(_ k: TrackKey) -> Bool { k.duration > 0 && closest(k)?.kept == true }
    /// A letra colada pela pessoa, sincronizada ou não.
    func given(for k: TrackKey) -> [String]? { k.duration > 0 ? closest(k)?.given : nil }
    func give(_ lines: [String], for k: TrackKey) { put(Entry(duration: k.duration, lines: [], times: [], failures: 0, given: lines), k); prune() }

    func save(_ lines: [LyricLine], for k: TrackKey, edited: Bool = false) {
        guard edited || !isEdited(k) else { return }
        put(Entry(duration: k.duration, lines: lines.map(\.text), times: lines.map { (($0.time ?? 0) * 100).rounded() / 100 }, failures: 0,
                  index: lines.map { $0.guessed || $0.text == "♪" ? -1 : 0 }, edited: edited ? true : nil, given: edited ? nil : given(for: k)), k)
        prune()
    }
    /// Conta a falha sem perder o começo que já estava bom.
    func fail(_ k: TrackKey) {
        var e = closest(k) ?? Entry(duration: k.duration, lines: [], times: [], failures: 0)
        e.failures += 1; put(e, k)
    }

    /// A pessoa apagou a letra desta música: não cria outra até ela pedir (`forget`).
    func reject(_ k: TrackKey) { put(Entry(duration: k.duration, lines: [], times: [], failures: Self.rejected), k) }
    func isRejected(_ k: TrackKey) -> Bool { failures(on: k) >= Self.rejected }
    func forget(_ k: TrackKey) {
        let rest = entries(k).filter { !k.matches($0.duration) }
        if rest.isEmpty { try? FileManager.default.removeItem(at: file(k)) } else { try? JSONEncoder().encode(rest).write(to: file(k), options: .atomic) }
    }

    private func put(_ e: Entry, _ k: TrackKey) {
        let all = entries(k).filter { !k.matches($0.duration) } + [e]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? JSONEncoder().encode(all).write(to: file(k), options: .atomic)
    }

    private func files() -> [(url: URL, date: Date, size: Int)] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        return ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys))) ?? []).filter { $0.pathExtension == "json" }.map {
            let v = try? $0.resourceValues(forKeys: keys)
            return ($0, v?.contentModificationDate ?? .distantPast, v?.fileSize ?? 0)
        }
    }
    private func prune() {
        let f = files()
        guard f.count > Self.limit else { return }
        var extra = f.count - Self.limit
        for x in f.sorted(by: { $0.date < $1.date }) where extra > 0 {
            let all = (try? Data(contentsOf: x.url)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
            if all.contains(where: { $0.edited == true || $0.given != nil }) { continue }
            try? FileManager.default.removeItem(at: x.url); extra -= 1
        }
    }
    func usage() -> (songs: Int, bytes: Int) { let f = files(); return (f.count, f.reduce(0) { $0 + $1.size }) }
    func clear() { files().forEach { try? FileManager.default.removeItem(at: $0.url) } }
}
