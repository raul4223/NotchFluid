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

/// Letras que o app sincronizou ouvindo. Guarda só o texto e o segundo de cada linha (uns 2 a 4 KB por música), nunca som.
/// Um arquivo pequeno por música, lido só quando ela toca; passando do limite, saem as que não tocam há mais tempo.
final class LearnedLyrics {
    static let shared = LearnedLyrics()
    struct Entry: Codable { var duration: Double; var lines: [String]; var times: [Double]; var failures: Int }
    static let limit = 1500, maxFailures = 2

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
        entries(k).filter { k.matches($0.duration) }.min { abs($0.duration - k.duration) < abs($1.duration - k.duration) }
    }

    func lines(for k: TrackKey) -> [LyricLine]? {
        guard k.duration > 0, let e = closest(k), !e.times.isEmpty, e.times.count == e.lines.count else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file(k).path)      // usada agora: sai por último
        return zip(e.times, e.lines).map { LyricLine(time: $0, text: $1) }
    }
    /// Já ouviu até o fim e não deu certo vezes demais.
    func gaveUp(on k: TrackKey) -> Bool { (closest(k)?.failures ?? 0) >= Self.maxFailures }

    func save(_ lines: [LyricLine], for k: TrackKey) {
        put(Entry(duration: k.duration, lines: lines.map(\.text), times: lines.map { (($0.time ?? 0) * 100).rounded() / 100 }, failures: 0), k)
        prune()
    }
    func fail(_ k: TrackKey) { put(Entry(duration: k.duration, lines: [], times: [], failures: (closest(k)?.failures ?? 0) + 1), k) }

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
        for x in f.sorted(by: { $0.date < $1.date }).prefix(f.count - Self.limit) { try? FileManager.default.removeItem(at: x.url) }
    }
    func usage() -> (songs: Int, bytes: Int) { let f = files(); return (f.count, f.reduce(0) { $0 + $1.size }) }
    func clear() { files().forEach { try? FileManager.default.removeItem(at: $0.url) } }
}
