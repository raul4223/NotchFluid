import Foundation
import AppKit

/// Uma faixa da lista que está tocando.
struct ListTrack: Equatable {
    let key: String              // uri do Spotify ou id do vídeo
    let title: String
    let artist: String
    var image: URL?
}

/// A lista lida direto do player quando ele não informa a fila ao macOS.
struct PlaylistInfo {
    enum Player: Equatable {
        case spotify(context: String)
        case browser(bundle: String, list: String?, music: Bool)
    }
    let player: Player
    let name: String
    var tracks: [ListTrack]
    /// Posição da música atual quando o player a informa.
    var current: Int?
    /// Aleatório ligado: a ordem real só o player sabe. nil = ainda não se sabe.
    var shuffled: Bool? = false
    /// Sugestões, não uma lista.
    var related = false
}

/// Spotify: o app grava no Mac qual lista está tocando; as músicas vêm da página pública dela (sem login).
/// YouTube e YouTube Music: o endereço da aba diz a lista; as músicas vêm da página pública (sem cookies).
/// O app Música não precisa disto: ele já informa a fila ao macOS.
enum PlaylistSource {
    private static let chromium: Set<String> = ["com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "com.brave.Browser",
                                                "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium"]
    private static var cache: (key: String, info: PlaylistInfo)?
    private static let lock = NSLock()

    static func supports(_ bundle: String) -> Bool { owner(bundle) != nil }

    private static func owner(_ b: String) -> String? {
        if b == "com.spotify.client" { return b }
        if b.hasPrefix("com.apple.Safari") || b.hasPrefix("com.apple.WebKit") { return "com.apple.Safari" }
        // apps instalados pelo navegador ("YouTube Music") têm o prefixo dele
        return chromium.first { b == $0 } ?? chromium.first { b.hasPrefix($0 + ".app.") }
    }

    /// Fora da main: roda osascript e baixa a página.
    static func load(bundle: String, title: String) -> PlaylistInfo? {
        switch owner(bundle) {
        case nil: return nil
        case "com.spotify.client": return spotify()
        case let b?: return youtube(b, title: title)
        }
    }

    // MARK: Spotify

    private static func spotify() -> PlaylistInfo? {
        guard let ctx = spotifyContext() else { return nil }
        let p = ctx.split(separator: ":").map(String.init)
        guard p.count == 3, ["playlist", "album", "artist", "show"].contains(p[1]), p[2].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return cached(ctx) {
            guard let html = get("https://open.spotify.com/embed/\(p[1])/\(p[2])") else { return nil }
            return parseSpotify(html, context: ctx)
        }
    }
    /// Pergunta ao Spotify se o aleatório está ligado. Fica fora do `load` porque na primeira vez o macOS pede a permissão
    /// de Automação; até a resposta (ou sem ela) a lista aparece inteira, sem afirmar qual é a próxima.
    static func spotifyShuffling() -> Bool? {
        guard running("com.spotify.client") else { return nil }
        return script("tell application id \"com.spotify.client\" to return shuffling as text").map { $0 != "false" }
    }

    static func parseSpotify(_ html: String, context: String) -> PlaylistInfo? {
        guard let a = html.range(of: "__NEXT_DATA__\""), let b = html.range(of: ">", range: a.upperBound..<html.endIndex),
              let c = html.range(of: "</script>", range: b.upperBound..<html.endIndex),
              let o = try? JSONSerialization.jsonObject(with: Data(html[b.upperBound..<c.lowerBound].utf8)),
              let e = dig(o, "props", "pageProps", "state", "data", "entity") as? [String: Any],
              let list = e["trackList"] as? [[String: Any]] else { return nil }
        let t = list.compactMap { t -> ListTrack? in
            guard let u = t["uri"] as? String, let n = t["title"] as? String else { return nil }
            return ListTrack(key: u, title: n, artist: (t["subtitle"] as? String ?? "").replacingOccurrences(of: "\u{a0}", with: " "))
        }
        return t.isEmpty ? nil : PlaylistInfo(player: .spotify(context: context), name: e["name"] as? String ?? "", tracks: t, shuffled: nil)
    }

    /// O Spotify guarda o último pedido de reprodução; o primeiro campo dele é o endereço da lista. Só esse campo é lido.
    private static func spotifyContext() -> String? {
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Spotify/PersistentCache/Users")
        let files = ((try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? [])
            .map { $0.appendingPathComponent("list_player_play_request") }
        func date(_ u: URL) -> Date { (try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date) ?? .distantPast }
        guard let f = files.max(by: { date($0) < date($1) }), let d = try? Data(contentsOf: f) else { return nil }
        return spotifyContext(in: d)
    }
    static func spotifyContext(in d: Data) -> String? {
        guard let a = d.range(of: Data("spotify:".utf8)), a.lowerBound < 16 else { return nil }
        let s = d[a.lowerBound...].prefix(120).prefix { $0 == 0x3A || ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x61 && $0 <= 0x7A) }
        return String(data: Data(s), encoding: .utf8)
    }

    /// Capa de uma faixa do Spotify (a página da lista não traz).
    static func spotifyCover(_ uri: String) -> URL? {
        guard let s = get("https://open.spotify.com/oembed?url=" + uri),
              let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { return nil }
        return (o["thumbnail_url"] as? String).flatMap(URL.init(string:))
    }

    // MARK: YouTube

    private static func youtube(_ browser: String, title: String) -> PlaylistInfo? {
        guard running(browser) else { return nil }
        let safari = browser == "com.apple.Safari"
        // só pede as abas do YouTube; as outras não são lidas
        let out = script("""
        set r to ""
        tell application id "\(browser)"
          repeat with w in windows
            try
              repeat with t in (tabs of w whose URL contains "youtube.com/watch")
                set r to r & (URL of t) & tab & (\(safari ? "name" : "title") of t) & linefeed
              end repeat
            end try
          end repeat
        end tell
        return r
        """) ?? ""
        let tabs = out.split(separator: "\n").map { $0.split(separator: "\t", maxSplits: 1).map(String.init) }.filter { $0.count == 2 }
        let t = tabs.first { !title.isEmpty && $0[1].localizedCaseInsensitiveContains(title) } ?? (tabs.count == 1 ? tabs[0] : nil)
        guard let t, let c = URLComponents(string: t[0]), let host = c.host, host == "youtube.com" || host.hasSuffix(".youtube.com"),
              let id = c.queryItems?.first(where: { $0.name == "v" })?.value, valid(id) else { return nil }
        let music = host == "music.youtube.com"
        // no YouTube Music, uma música solta sempre continua no rádio dela
        let list = c.queryItems?.first { $0.name == "list" }?.value.flatMap { valid($0) ? $0 : nil } ?? (music ? "RDAMVM" + id : nil)
        let player = PlaylistInfo.Player.browser(bundle: browser, list: list, music: music)
        var info = cached(list ?? id, must: { $0.player == player && ($0.related || $0.tracks.contains { $0.key == id }) }) {
            guard let html = get("https://www.youtube.com/watch?v=\(id)" + (list.map { "&list=" + $0 } ?? "")) else { return nil }
            return parseYouTube(html, player: player)
        }
        if let i = info, !i.related { info?.current = i.tracks.firstIndex { $0.key == id } }
        return info
    }
    private static func valid(_ s: String) -> Bool { !s.isEmpty && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } }

    static func parseYouTube(_ html: String, player: PlaylistInfo.Player) -> PlaylistInfo? {
        guard let a = html.range(of: "ytInitialData = "), let b = html.range(of: ";</script>", range: a.upperBound..<html.endIndex),
              let o = try? JSONSerialization.jsonObject(with: Data(html[a.upperBound..<b.lowerBound].utf8)),
              let r = dig(o, "contents", "twoColumnWatchNextResults") else { return nil }
        func track(_ id: String, _ t: String, _ a: String) -> ListTrack {
            ListTrack(key: id, title: t, artist: a, image: URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg"))
        }
        if let p = dig(r, "playlist", "playlist") as? [String: Any], let items = p["contents"] as? [[String: Any]] {
            let t = items.compactMap { x -> ListTrack? in
                guard let v = x["playlistPanelVideoRenderer"] as? [String: Any], let id = v["videoId"] as? String, valid(id) else { return nil }
                return track(id, text(v["title"]), text(v["longBylineText"]))
            }
            if !t.isEmpty { return PlaylistInfo(player: player, name: p["title"] as? String ?? "", tracks: t) }
        }
        let side = (dig(r, "secondaryResults", "secondaryResults", "results") as? [[String: Any]]) ?? []
        let rows = side.flatMap { (dig($0, "itemSectionRenderer", "contents") as? [[String: Any]]) ?? [$0] }
        let t = rows.compactMap { x -> ListTrack? in
            guard let l = x["lockupViewModel"] as? [String: Any], l["contentType"] as? String == "LOCKUP_CONTENT_TYPE_VIDEO",
                  let id = l["contentId"] as? String, valid(id), let m = dig(l, "metadata", "lockupMetadataViewModel"),
                  let n = dig(m, "title", "content") as? String else { return nil }
            let row = (dig(m, "metadata", "contentMetadataViewModel", "metadataRows") as? [[String: Any]])?.first
            let by = (row?["metadataParts"] as? [[String: Any]])?.first.flatMap { dig($0, "text", "content") as? String } ?? ""
            return track(id, n, by)
        }
        return t.isEmpty ? nil : PlaylistInfo(player: player, name: "", tracks: t, related: true)
    }
    private static func text(_ o: Any?) -> String {
        guard let d = o as? [String: Any] else { return "" }
        return d["simpleText"] as? String ?? ((d["runs"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? "")
    }

    // MARK: tocar um item

    static func play(_ key: String, in p: PlaylistInfo.Player) {
        switch p {
        case .spotify: guard running("com.spotify.client") else { return }
        case .browser(let b, _, _): guard running(b) else { return }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            switch p {
            case .spotify(let ctx):
                _ = script("on run a\ntell application id \"com.spotify.client\" to play track (item 1 of a) in context (item 2 of a)\nend run", [key, ctx])
            case .browser(let b, let list, let music):
                let u = "https://\(music ? "music" : "www").youtube.com/watch?v=\(key)" + (list.map { "&list=" + $0 } ?? "")
                let now = cachedTabTitle()
                _ = script("""
                on run a
                  set alvo to missing value
                  tell application id "\(b)"
                    repeat with w in windows
                      try
                        repeat with t in (tabs of w whose URL contains "youtube.com/watch")
                          if alvo is missing value or (\(b == "com.apple.Safari" ? "name" : "title") of t) contains (item 2 of a) then set alvo to contents of t
                        end repeat
                      end try
                    end repeat
                    if alvo is not missing value then set URL of alvo to (item 1 of a)
                  end tell
                end run
                """, [u, now])
            }
        }
    }
    private static func cachedTabTitle() -> String { DispatchQueue.main.sync { NowPlayingService.shared.title } }

    // MARK: utilidades

    /// Um "tell" abriria o app fechado.
    private static func running(_ id: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }

    private static func cached(_ key: String, must: (PlaylistInfo) -> Bool = { _ in true }, _ make: () -> PlaylistInfo?) -> PlaylistInfo? {
        lock.lock(); let c = cache; lock.unlock()
        if let c, c.key == key, must(c.info) { return c.info }
        guard let i = make() else { return nil }
        lock.lock(); cache = (key, i); lock.unlock()
        return i
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral            // sem cookies nem histórico
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 10
        return URLSession(configuration: c)
    }()
    private static func get(_ s: String) -> String? {
        guard let u = URL(string: s) else { return nil }
        var r = URLRequest(url: u)
        r.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
        r.setValue(Locale.preferredLanguages.first ?? "pt-BR", forHTTPHeaderField: "Accept-Language")
        let sem = DispatchSemaphore(value: 0)
        var out: String?
        session.dataTask(with: r) { d, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200, let d { out = String(decoding: d, as: UTF8.self) }
            sem.signal()
        }.resume()
        sem.wait()
        return out
    }

    /// O pedido de permissão de Automação segura o osascript até a pessoa responder, por isso o limite de tempo.
    private static func script(_ s: String, _ args: [String] = []) -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", s] + args
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: kill)
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit(); kill.cancel()
        guard p.terminationStatus == 0 else { return nil }
        return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static func dig(_ o: Any, _ path: String...) -> Any? {
        var c: Any? = o
        for k in path { c = (c as? [String: Any])?[k] }
        return c
    }
}
