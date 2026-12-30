import Foundation

/// Quanto dura uma música, do jeito que o player informou. Com crossfade, o app do Spotify informa cada música mais
/// curta (os segundos do crossfade + 0,067), e os outros players, inclusive o Spotify na web, informam inteira.
struct TrackSpan {
    let duration: Double
    /// Só no app do Spotify: quanto ele deve ter cortado. nil = o player informa a música inteira.
    let cut: Double?
    var full: Double { duration + (cut ?? 0) }
    static let tolerance = 2.0

    /// A mesma duração? Devolve a diferença (menor = mais certo), ou nil se não é.
    func gap(_ o: TrackSpan) -> Double? {
        let a = [duration, full], b = [o.duration, o.full]
        let best = a.flatMap { x in b.map { abs(x - $0) } }.min()!
        if best <= Self.tolerance { return best }
        // crossfade diferente do que o Spotify usa hoje: a diferença ainda é um número exato de segundos (1 a 12)
        guard cut != nil || o.cut != nil else { return nil }
        let d = abs(duration - o.duration), exact = { (x: Double) in (1...12).contains(x.rounded()) && abs(x - x.rounded()) <= 0.12 }
        return exact(d - SpotifyCut.extra) || cut != nil && o.cut != nil && exact(d) ? Self.tolerance + d : nil
    }
}

/// O crossfade do app do Spotify, lido das preferências dele (só leitura).
enum SpotifyCut {
    static let extra = 0.067
    private static let lock = NSLock()
    private static var last: (file: URL, date: Date, cut: Double)?, checked = Date.distantPast

    /// Segundos que o app do Spotify corta da duração agora; 0 com o crossfade desligado.
    static func current() -> Double {
        lock.lock(); defer { lock.unlock() }
        if Date().timeIntervalSince(checked) < 5 { return last?.cut ?? 0 }
        checked = Date()
        let users = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Spotify/Users")
        let found = ((try? FileManager.default.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? []).compactMap { u -> (URL, Date)? in
            let f = u.appendingPathComponent("prefs")
            return ((try? FileManager.default.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date).map { (f, $0) }
        }
        guard let (file, date) = found.max(by: { $0.1 < $1.1 }) else { last = nil; return 0 }
        if let l = last, l.file == file, l.date == date { return l.cut }
        let cut = (try? Data(contentsOf: file)).map { parse(String(decoding: $0, as: UTF8.self)) } ?? 0
        last = (file, date, cut)
        return cut
    }
    static func parse(_ prefs: String) -> Double {
        func value(_ k: String) -> String? {
            prefs.split(whereSeparator: \.isNewline).last { $0.hasPrefix(k + "=") }.map { String($0.dropFirst(k.count + 1)) }
        }
        guard value("audio.crossfade_v2") == "true", let ms = value("audio.crossfade.time_v2").flatMap(Double.init), ms > 0, ms <= 12_000 else { return 0 }
        return ms / 1000 + extra
    }
}
