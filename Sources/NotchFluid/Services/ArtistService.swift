import SwiftUI
import AppKit

struct ArtistSong: Identifiable, Equatable { let id: String; let title: String; let detail: String; let art: URL?; let link: URL? }

/// Músicas mais populares e álbuns do artista que está tocando, e o clique que toca no mesmo app.
/// Spotify: página pública do artista, com os endereços do próprio Spotify. Outros players: busca pública do iTunes (só o nome do artista).
/// Só roda se a pessoa ligar.
final class ArtistService: ObservableObject {
    enum Source: Equatable {
        case spotify, music, youtube(String), other
        init(_ bundle: String) {
            self = switch bundle {
            case "com.spotify.client": .spotify
            case "com.apple.Music": .music
            case let b where PlaylistSource.supports(b): .youtube(b)
            default: .other
            }
        }
    }
    private struct Page { var name: String, subtitle: String, photo: URL?, songs: [ArtistSong], albums: [ArtistSong], uri: String? }

    static let shared = ArtistService()
    @Published private(set) var name = ""
    @Published private(set) var subtitle = ""
    @Published private(set) var photo: URL?
    @Published private(set) var songs: [ArtistSong] = []
    @Published private(set) var albums: [ArtistSong] = []
    @Published private(set) var loading = false
    @Published private(set) var source = Source.other
    private var uri: String?                 // artista no Spotify
    private var key = ""
    private var cache: [String: Page] = [:]

    func load(_ artist: String, from bundle: String) {
        guard Prefs.shared.onlineArtist, !artist.isEmpty else { return }
        let src = Source(bundle), k = (src == .spotify ? "spotify|" : "itunes|") + artist
        source = src
        guard k != key || (songs.isEmpty && !loading) else { return }
        key = k
        if let c = cache[k] { show(c); loading = false; return }
        show(Page(name: artist, subtitle: "", photo: nil, songs: [], albums: [], uri: nil)); loading = true
        Task {
            var page: Page?
            if src == .spotify { page = await Self.spotify(artist) }
            let own = page != nil || src != .spotify
            let p: Page
            if let page { p = page } else { p = await Self.itunes(artist) }
            await MainActor.run {
                if own, !p.songs.isEmpty { self.cache[k] = p }            // o plano B do Spotify não fica guardado
                guard self.key == k else { return }
                withAnimation(Anim.tab) { self.show(p); self.loading = false }
            }
        }
    }
    private func show(_ p: Page) { name = p.name; subtitle = p.subtitle; photo = p.photo; songs = p.songs; albums = p.albums; uri = p.uri }

    // MARK: tocar

    var hint: String {
        switch source {
        case .spotify: L("Tocar no Spotify")
        case .youtube: L("Tocar no YouTube")
        case .music: L("Tocar no Música")
        case .other: L("Abrir no Apple Music")
        }
    }

    /// Toca no app que já está em uso. Se ele não aceitar o comando, abre a página da música nele.
    func play(_ i: ArtistSong, album: Bool) {
        Haptics.tap()
        let src = source, artist = Self.main(name), ctx = uri, now = NowPlayingService.shared.title
        let after = album ? [] : songs.drop { $0.id != i.id }.map(\.id)
        DispatchQueue.global(qos: .userInitiated).async {
            switch src {
            case .spotify:
                guard i.id.hasPrefix("spotify:") else {                    // veio do iTunes: o endereço no Spotify não é conhecido
                    let q = "\(artist) \(i.title)".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                    Self.open(URL(string: "spotify:search:" + q), in: "com.spotify.client"); return
                }
                if PlaylistSource.playSpotify(i.id, context: album ? nil : ctx) { return }
                if album ? SpotifyConnect.shared.play(context: i.id) : SpotifyConnect.shared.play(uris: after) { return }
                Self.open(i.link, in: "com.spotify.client")
            case .music:
                if !album, PlaylistSource.playMusicLibrary(i.title, artist: artist) { return }
                Self.open(i.link, in: "com.apple.Music")
            case .youtube(let b):
                if PlaylistSource.playYouTube(i.title, artist: artist, album: album, bundle: b, now: now) { return }
                Self.open(i.link, in: nil)
            case .other: Self.open(i.link, in: nil)
            }
        }
    }
    private static func open(_ u: URL?, in app: String?) {
        guard let u else { return }
        DispatchQueue.main.async {
            FullscreenPlayer.shared.hide()
            if let app, let a = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) { NSWorkspace.shared.open([u], withApplicationAt: a, configuration: NSWorkspace.OpenConfiguration()) }
            else { NSWorkspace.shared.open(u) }
        }
    }

    // MARK: fontes

    private static func spotify(_ artist: String) async -> Page? {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                c.resume(returning: PlaylistSource.spotifyArtist(artist).map {
                    let n = $0.listeners.formatted(.number.notation(.compactName))
                    return Page(name: $0.name.isEmpty ? artist : $0.name, subtitle: $0.listeners > 0 ? L("\(n) ouvintes mensais") : "", photo: $0.photo,
                                songs: Array($0.songs.prefix(10)), albums: Array($0.albums.prefix(12)), uri: $0.uri)
                })
            }
        }
    }

    /// O player costuma juntar convidados ("A, B & C"): o principal.
    private static func main(_ a: String) -> String { a.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.trimmingCharacters(in: .whitespaces) ?? a }

    private static func itunes(_ artist: String) async -> Page {
        let main = main(artist)
        async let s = search(main, entity: "song", limit: 25)
        async let a = search(main, entity: "album", limit: 25)
        let (sr, ar) = await (s, a)
        func own(_ o: [String: Any]) -> Bool { (o["artistName"] as? String ?? "").localizedCaseInsensitiveContains(main) }
        var seen = Set<String>()
        let songs: [ArtistSong] = sr.filter(own).compactMap { o in
            guard let id = o["trackId"] as? Int, let t = o["trackName"] as? String, seen.insert(t.lowercased()).inserted else { return nil }
            return ArtistSong(id: "\(id)", title: t, detail: [o["collectionName"] as? String ?? "", year(o)].filter { !$0.isEmpty }.joined(separator: " · "),
                              art: art(o), link: (o["trackViewUrl"] as? String).flatMap(URL.init(string:)))
        }
        let albums: [ArtistSong] = ar.filter(own).compactMap { o in
            guard let id = o["collectionId"] as? Int, let t = o["collectionName"] as? String else { return nil }
            return ArtistSong(id: "\(id)", title: t, detail: year(o), art: art(o), link: (o["collectionViewUrl"] as? String).flatMap(URL.init(string:)))
        }
        let first = sr.first(where: own), page = first?["artistViewUrl"] as? String
        let photo: URL? = await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: page.flatMap(PlaylistSource.applePhoto)) }
        }
        return Page(name: artist, subtitle: first?["primaryGenreName"] as? String ?? "", photo: photo, songs: Array(songs.prefix(6)), albums: Array(albums.prefix(10)), uri: nil)
    }

    private static func year(_ o: [String: Any]) -> String { String((o["releaseDate"] as? String ?? "").prefix(4)) }
    private static func art(_ o: [String: Any]) -> URL? {
        (o["artworkUrl100"] as? String).flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "300x300")) }
    }
    private static func search(_ term: String, entity: String, limit: Int) async -> [[String: Any]] {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: term), .init(name: "entity", value: entity),
                        .init(name: "attribute", value: "artistTerm"), .init(name: "limit", value: "\(limit)")]
        guard let u = c.url, let (d, _) = try? await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 8)),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [] }
        return o["results"] as? [[String: Any]] ?? []
    }
}
