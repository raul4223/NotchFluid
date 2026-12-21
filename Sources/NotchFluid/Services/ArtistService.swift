import SwiftUI
import AppKit

struct ArtistSong: Identifiable, Equatable { let id: Int; let title: String; let detail: String; let art: URL?; let link: URL? }

/// Músicas mais populares e álbuns do artista que está tocando (iTunes Search, pública e sem conta).
/// Só roda se a pessoa ligar: envia o nome do artista e nada mais.
final class ArtistService: ObservableObject {
    static let shared = ArtistService()
    @Published private(set) var name = ""
    @Published private(set) var genre = ""
    @Published private(set) var songs: [ArtistSong] = []
    @Published private(set) var albums: [ArtistSong] = []
    @Published private(set) var loading = false
    private var cache: [String: (String, [ArtistSong], [ArtistSong])] = [:]

    func load(_ artist: String) {
        guard Prefs.shared.onlineArtist, !artist.isEmpty else { return }
        guard artist != name || (songs.isEmpty && !loading) else { return }
        name = artist
        if let c = cache[artist] { genre = c.0; songs = c.1; albums = c.2; return }
        genre = ""; songs = []; albums = []; loading = true
        Task {
            // o player costuma juntar convidados ("A, B & C"): procura o principal
            let main = artist.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.trimmingCharacters(in: .whitespaces) ?? artist
            async let s = Self.search(main, entity: "song", limit: 25)
            async let a = Self.search(main, entity: "album", limit: 25)
            let (sr, ar) = await (s, a)
            func own(_ o: [String: Any]) -> Bool {
                (o["artistName"] as? String ?? "").localizedCaseInsensitiveContains(main)
            }
            var seen = Set<String>()
            let songs: [ArtistSong] = sr.filter(own).compactMap { o in
                guard let id = o["trackId"] as? Int, let t = o["trackName"] as? String, seen.insert(t.lowercased()).inserted else { return nil }
                return ArtistSong(id: id, title: t, detail: [o["collectionName"] as? String ?? "", Self.year(o)].filter { !$0.isEmpty }.joined(separator: " · "),
                                  art: Self.art(o), link: (o["trackViewUrl"] as? String).flatMap(URL.init(string:)))
            }
            let albums: [ArtistSong] = ar.filter(own).compactMap { o in
                guard let id = o["collectionId"] as? Int, let t = o["collectionName"] as? String else { return nil }
                return ArtistSong(id: id, title: t, detail: Self.year(o), art: Self.art(o), link: (o["collectionViewUrl"] as? String).flatMap(URL.init(string:)))
            }
            let g = sr.first(where: own)?["primaryGenreName"] as? String ?? ""
            await MainActor.run {
                guard self.name == artist else { return }
                self.cache[artist] = (g, Array(songs.prefix(6)), Array(albums.prefix(10)))
                withAnimation(Anim.tab) { self.genre = g; self.songs = Array(songs.prefix(6)); self.albums = Array(albums.prefix(10)); self.loading = false }
            }
        }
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
