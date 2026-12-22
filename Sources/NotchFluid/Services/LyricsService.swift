import Foundation
import SwiftUI

/// Uma linha da letra (sincronizada: `time` em segundos; letra simples: time = nil).
struct LyricLine: Equatable { let time: Double?; let text: String }

/// Busca letras na LRCLIB (lrclib.net — base aberta, gratuita, sem chave). Envia só título/artista/álbum/duração.
/// Ordem: busca exata (/api/get) → busca aberta (/api/search) escolhendo a duração mais próxima.
final class LyricsService: ObservableObject {
    static let shared = LyricsService()
    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var synced = false
    @Published private(set) var loading = false
    var available: Bool { !lines.isEmpty }

    private var currentKey = ""
    private var cache: [String: ([LyricLine], Bool)] = [:]
    private var task: URLSessionDataTask?

    func update(title: String, artist: String, album: String, duration: Double) {
        let key = "\(title)|\(artist)"
        guard key != currentKey else { return }
        currentKey = key
        task?.cancel()
        guard !title.isEmpty, Prefs.shared.onlineLyrics else { loading = false; set([], false); return }
        if let c = cache[key] { set(c.0, c.1); return }
        set([], false)
        if CommandLine.arguments.contains("--no-lyrics") { return }      // teste: música sem letra
        loading = true
        fetchExact(title: title, artist: artist, album: album, duration: duration) { [weak self] res in
            if let res { self?.finish(key, res); return }
            self?.fetchSearch(title: title, artist: artist, duration: duration) { res in
                self?.finish(key, res ?? ([], false))
            }
        }
    }

    /// Ligou ou desligou a busca de letras nos Ajustes: esquece a atual e tenta de novo.
    func reset() {
        currentKey = ""
        let p = NowPlayingService.shared
        update(title: p.title, artist: p.artist, album: p.album, duration: p.duration)
    }

    private func finish(_ key: String, _ r: ([LyricLine], Bool)) {
        DispatchQueue.main.async {
            self.cache[key] = r
            guard key == self.currentKey else { return }
            self.loading = false
            self.set(r.0, r.1)
        }
    }
    private func set(_ l: [LyricLine], _ s: Bool) {
        withAnimation(Anim.tab) { lines = l; synced = s }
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

    private func request(_ path: String, _ items: [URLQueryItem], _ done: @escaping (Any?) -> Void) {
        var c = URLComponents(string: "https://lrclib.net/api/" + path)!
        c.queryItems = items
        var req = URLRequest(url: c.url!, timeoutInterval: 8)
        req.setValue("NotchFluid/1.0", forHTTPHeaderField: "User-Agent")
        task = URLSession.shared.dataTask(with: req) { data, resp, _ in
            guard let data, (resp as? HTTPURLResponse)?.statusCode == 200 else { done(nil); return }
            done(try? JSONSerialization.jsonObject(with: data))
        }
        task?.resume()
    }

    private func fetchExact(title: String, artist: String, album: String, duration: Double,
                            _ done: @escaping (([LyricLine], Bool)?) -> Void) {
        var items = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        request("get", items) { obj in done((obj as? [String: Any]).flatMap(Self.parse)) }
    }

    private func fetchSearch(title: String, artist: String, duration: Double,
                             _ done: @escaping (([LyricLine], Bool)?) -> Void) {
        let q = [artist, Self.clean(title)].filter { !$0.isEmpty }.joined(separator: " ")
        request("search", [URLQueryItem(name: "q", value: q)]) { obj in
            let arr = (obj as? [[String: Any]]) ?? []
            // prefere letra sincronizada e duração mais próxima (±15 s quando há duração)
            let best = arr
                .filter { duration <= 0 || abs((($0["duration"] as? Double) ?? 0) - duration) <= 15 }
                .sorted {
                    let s0 = ($0["syncedLyrics"] as? String) != nil ? 0 : 1, s1 = ($1["syncedLyrics"] as? String) != nil ? 0 : 1
                    if s0 != s1 { return s0 < s1 }
                    return abs((($0["duration"] as? Double) ?? 0) - duration) < abs((($1["duration"] as? Double) ?? 0) - duration)
                }
                .first
            done(best.flatMap(Self.parse))
        }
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
