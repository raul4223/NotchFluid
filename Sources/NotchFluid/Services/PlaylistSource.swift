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

    private static func spotifyEntity(_ html: String) -> [String: Any]? {
        guard let a = html.range(of: "__NEXT_DATA__\""), let b = html.range(of: ">", range: a.upperBound..<html.endIndex),
              let c = html.range(of: "</script>", range: b.upperBound..<html.endIndex),
              let o = try? JSONSerialization.jsonObject(with: Data(html[b.upperBound..<c.lowerBound].utf8)) else { return nil }
        return dig(o, "props", "pageProps", "state", "data", "entity") as? [String: Any]
    }

    static func parseSpotify(_ html: String, context: String) -> PlaylistInfo? {
        guard let e = spotifyEntity(html), let list = e["trackList"] as? [[String: Any]] else { return nil }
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

    // MARK: página do artista no Spotify

    struct SpotifyArtist { let uri: String; let name: String; let listeners: Int; let photo: URL?; let songs: [ArtistSong]; let albums: [ArtistSong] }

    /// O artista da faixa atual, pela página pública dele (sem login). Fora da main. `artist` é o nome que o player informou.
    static func spotifyArtist(_ artist: String) -> SpotifyArtist? {
        guard let uri = spotifyArtistURI(artist), let id = spotifyID(uri, "artist"),
              let html = get("https://open.spotify.com/artist/\(id)") else { return nil }
        return parseSpotifyArtist(html, uri: uri)
    }

    private static func spotifyArtistURI(_ artist: String) -> String? {
        for wait in [0.0, 1.2] {                             // na troca de música, o Spotify pode responder ainda com a anterior
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
            guard running("com.spotify.client"),
                  let t = script("tell application id \"com.spotify.client\" to return id of current track"),
                  let id = spotifyID(t, "track"), let html = get("https://open.spotify.com/embed/track/\(id)"),
                  let all = spotifyEntity(html)?["artists"] as? [[String: Any]] else { return nil }
            // o nome informado pode juntar convidados; o principal vem primeiro
            if let a = all.first(where: { artist.localizedCaseInsensitiveContains($0["name"] as? String ?? "") }) { return a["uri"] as? String }
        }
        return nil
    }

    static func parseSpotifyArtist(_ html: String, uri: String) -> SpotifyArtist? {
        guard let a = html.range(of: "<script id=\"initialState\""), let b = html.range(of: ">", range: a.upperBound..<html.endIndex),
              let c = html.range(of: "</script>", range: b.upperBound..<html.endIndex),
              let d = Data(base64Encoded: String(html[b.upperBound..<c.lowerBound]), options: .ignoreUnknownCharacters),
              let o = try? JSONSerialization.jsonObject(with: d), let e = dig(o, "entities", "items", uri) else { return nil }
        func list(_ path: String) -> [[String: Any]] { dig(e, "discography", path, "items") as? [[String: Any]] ?? [] }
        func cover(_ o: Any) -> URL? {
            let s = dig(o, "coverArt", "sources") as? [[String: Any]] ?? []
            let best = s.first { $0["height"] as? Int == 300 } ?? s.first
            return (best?["url"] as? String).flatMap(URL.init(string:))
        }
        let songs = list("topTracks").compactMap { i -> ArtistSong? in
            guard let t = i["track"] as? [String: Any], let u = t["uri"] as? String, let n = t["name"] as? String else { return nil }
            let al = t["albumOfTrack"] as? [String: Any] ?? [:]
            return ArtistSong(id: u, title: n, detail: al["name"] as? String ?? "", art: cover(al), link: URL(string: u))
        }
        var seen = Set<String>()
        let albums = (list("popularReleasesAlbums") + (list("albums") + list("singles")).compactMap { (dig($0, "releases", "items") as? [[String: Any]])?.first })
            .compactMap { r -> ArtistSong? in
                guard let u = r["uri"] as? String, let n = r["name"] as? String, seen.insert(u).inserted else { return nil }
                return ArtistSong(id: u, title: n, detail: (dig(r, "date", "year") as? Int).map(String.init) ?? "", art: cover(r), link: URL(string: u))
            }
        guard !songs.isEmpty || !albums.isEmpty else { return nil }
        // a página pública traz a foto de perfil; o banner largo só existe dentro do app
        let photo = (dig(e, "visuals", "avatarImage", "sources") as? [[String: Any]])?.max { $0["width"] as? Int ?? 0 < $1["width"] as? Int ?? 0 }
        return SpotifyArtist(uri: uri, name: dig(e, "profile", "name") as? String ?? "", listeners: dig(e, "stats", "monthlyListeners") as? Int ?? 0,
                             photo: (photo?["url"] as? String).flatMap(URL.init(string:)), songs: songs, albums: albums)
    }

    /// Foto do artista na página pública dele no Apple Music. Fora da main.
    static func applePhoto(_ page: String) -> URL? {
        guard page.hasPrefix("https://music.apple.com/"), let html = get(page),
              let a = html.range(of: "<meta property=\"og:image\" content=\""), let b = html.range(of: "\"", range: a.upperBound..<html.endIndex),
              let u = URL(string: String(html[a.upperBound..<b.lowerBound])), u.host?.hasSuffix(".mzstatic.com") == true else { return nil }
        return u.deletingLastPathComponent().appendingPathComponent("800x800bb.jpg")      // a do cartão vem em círculo, com fundo branco
    }

    private static func spotifyID(_ uri: String, _ kind: String) -> String? {
        let p = uri.split(separator: ":").map(String.init)
        return p.count == 3 && p[0] == "spotify" && p[1] == kind && p[2].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) ? p[2] : nil
    }

    /// Toca uma faixa ou um álbum no app do Spotify. Fora da main.
    static func playSpotify(_ uri: String, context: String?) -> Bool {
        guard running("com.spotify.client") else { return false }
        let tell = "tell application id \"com.spotify.client\" to play track (item 1 of a)" + (context == nil ? "" : " in context (item 2 of a)")
        return script("on run a\n\(tell)\nend run", [uri] + (context.map { [$0] } ?? [])) != nil
    }

    // MARK: tocar pelo nome (Música, YouTube)

    /// Só o que está na biblioteca: o app Música não deixa outro app tocar direto do catálogo. Fora da main.
    static func playMusicLibrary(_ title: String, artist: String) -> Bool {
        guard running("com.apple.Music") else { return false }
        return script("""
        on run a
          tell application id "com.apple.Music"
            set r to (every track of library playlist 1 whose name is (item 1 of a) and artist contains (item 2 of a))
            if r is {} then return "nao"
            play item 1 of r
            return "sim"
          end tell
        end run
        """, [title, artist]) == "sim"
    }

    /// Procura no YouTube e toca na aba que já está aberta. false = não há aba do YouTube ou nada parecido. Fora da main.
    static func playYouTube(_ title: String, artist: String, album: Bool, bundle: String, now: String) -> Bool {
        guard let b = owner(bundle), b != "com.spotify.client", let tab = youtubeTab(b, title: now) else { return false }
        let plain = title.replacingOccurrences(of: #"\s*[\(\[].*$| - (Single|EP)$"#, with: "", options: .regularExpression)
        var c = URLComponents(string: "https://www.youtube.com/results")!
        c.queryItems = [.init(name: "search_query", value: "\(artist) \(plain)" + (album ? " album" : ""))] + (album ? [.init(name: "sp", value: "EgIQAw==")] : [])
        guard let u = c.url?.absoluteString, let html = get(u), let hit = parseYouTubeSearch(html, title: plain, album: album) else { return false }
        play(hit.video, in: .browser(bundle: b, list: hit.list, music: tab.music))
        return true
    }

    static func parseYouTubeSearch(_ html: String, title: String, album: Bool) -> (video: String, list: String?)? {
        guard let a = html.range(of: "ytInitialData = "), let b = html.range(of: ";</script>", range: a.upperBound..<html.endIndex),
              let o = try? JSONSerialization.jsonObject(with: Data(html[a.upperBound..<b.lowerBound].utf8)),
              let s = dig(o, "contents", "twoColumnSearchResultsRenderer", "primaryContents", "sectionListRenderer", "contents") as? [[String: Any]] else { return nil }
        let hits = s.flatMap { dig($0, "itemSectionRenderer", "contents") as? [[String: Any]] ?? [] }.compactMap { x -> (String, String, String?)? in
            if !album, let v = x["videoRenderer"] as? [String: Any], let id = v["videoId"] as? String, valid(id) { return (text(v["title"]), id, nil) }
            if album, let l = x["lockupViewModel"] as? [String: Any],
               let w = dig(l, "rendererContext", "commandContext", "onTap", "innertubeCommand", "watchEndpoint"),
               let id = dig(w, "videoId") as? String, let p = dig(w, "playlistId") as? String, valid(id), valid(p) {
                return (dig(l, "metadata", "lockupMetadataViewModel", "title", "content") as? String ?? "", id, p)
            }
            return nil
        }
        return hits.first { $0.0.range(of: title, options: [.caseInsensitive, .diacriticInsensitive]) != nil }.map { ($0.1, $0.2) }
    }

    // MARK: YouTube

    /// As abas abertas cujo endereço contém um destes textos; as outras não são lidas. Fora da main.
    static func tabs(_ bundle: String, containing hosts: [String]) -> [(url: String, title: String)] {
        guard let browser = owner(bundle), browser != "com.spotify.client", running(browser) else { return [] }
        let out = script("""
        set r to ""
        tell application id "\(browser)"
          repeat with w in windows
            try
              repeat with t in (tabs of w whose \(hosts.map { "URL contains \"\($0)\"" }.joined(separator: " or ")))
                set r to r & (URL of t) & tab & (\(browser == "com.apple.Safari" ? "name" : "title") of t) & linefeed
              end repeat
            end try
          end repeat
        end tell
        return r
        """) ?? ""
        return out.split(separator: "\n").map { $0.split(separator: "\t", maxSplits: 1).map(String.init) }.filter { $0.count == 2 }.map { ($0[0], $0[1]) }
    }

    /// A aba do YouTube que está tocando.
    private static func youtubeTab(_ browser: String, title: String) -> (url: URLComponents, id: String, music: Bool)? {
        let tabs = tabs(browser, containing: ["youtube.com/watch"]).map { [$0.url, $0.title] }
        let t = tabs.first { !title.isEmpty && $0[1].localizedCaseInsensitiveContains(title) } ?? (tabs.count == 1 ? tabs[0] : nil)
        guard let t, let c = URLComponents(string: t[0]), let host = c.host, host == "youtube.com" || host.hasSuffix(".youtube.com"),
              let id = c.queryItems?.first(where: { $0.name == "v" })?.value, valid(id) else { return nil }
        return (c, id, host == "music.youtube.com")
    }

    private static func youtube(_ browser: String, title: String) -> PlaylistInfo? {
        guard let (c, id, music) = youtubeTab(browser, title: title) else { return nil }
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
                _ = playSpotify(key, context: ctx)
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
