import SwiftUI
import AppKit

struct QueueItem: Identifiable, Equatable {
    let id: String
    let offset: Int              // 1 = próxima
    let title: String
    let artist: String
    let artwork: NSImage?
    var image: URL? = nil        // capa a baixar quando a linha aparece
    var key: String? = nil       // faixa na lista lida do player
    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.offset == b.offset && a.title == b.title }
}

/// "A seguir": as próximas músicas que o player publica para o macOS (Música, Spotify, navegador…), pela mesma ponte
/// do "Tocando agora". Cada player decide quantas músicas mostra; alguns publicam só a atual.
/// Também guarda o que tocou nesta sessão, para haver algo útil quando o player não informa a fila.
final class QueueService: ObservableObject {
    static let shared = QueueService()
    @Published private(set) var upNext: [QueueItem] = []
    @Published private(set) var history: [QueueItem] = []
    @Published private(set) var loading = false
    /// Lista lida direto do player (Spotify, YouTube) quando ele não informa a fila ao macOS.
    @Published private(set) var list: PlaylistInfo?
    /// Este player tem lista, mas a pessoa ainda não ligou a busca.
    @Published private(set) var canOffer = false
    /// Teste: finge que o som vem deste app.
    static let testBundle = CommandLine.arguments.firstIndex(of: "--queue-from").map { CommandLine.arguments[$0 + 1] }
    private var users = 0
    private var token = 0
    private let queue = DispatchQueue(label: "nf.queue", qos: .userInitiated)
    private var lastKey = ""

    func acquire() { users += 1; if users == 1 { refresh() } }
    func release() { users = max(0, users - 1) }

    /// Chamado quando a música muda (NowPlayingService).
    func trackChanged(title: String, artist: String, previous: (String, String, NSImage?)?) {
        let key = title + "|" + artist
        guard key != lastKey else { return }
        lastKey = key
        if let p = previous, !p.0.isEmpty {
            history.removeAll { $0.title == p.0 && $0.artist == p.1 }
            history.insert(QueueItem(id: "h\(UUID().uuidString)", offset: 0, title: p.0, artist: p.1, artwork: p.2), at: 0)
            if history.count > 12 { history.removeLast() }
        }
        guard users > 0 else { upNext = []; list = nil; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.refresh() }
    }

    func refresh() {
        token += 1
        let t = token
        loading = upNext.isEmpty
        let np = NowPlayingService.shared
        let fake = Self.testBundle
        let bundle = fake ?? np.sourceBundleID, title = np.title, artist = np.artist, allowed = Prefs.shared.onlineQueue
        queue.async {
            var items: [QueueItem] = []
            if fake == nil, let d = NowPlayingService.shared.bridge("nf_queue"),
               let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
                for o in a {
                    guard let off = o["offset"] as? Int, off > 0, let title = o["title"] as? String, !title.isEmpty else { continue }
                    let art = (o["artwork"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap(NSImage.init(data:))
                    items.append(QueueItem(id: (o["id"] as? String ?? title) + "#\(off)", offset: off, title: title,
                                           artist: o["artist"] as? String ?? "", artwork: art))
                }
            }
            // com a conta conectada, a API dá a ordem certa mesmo no aleatório
            if items.isEmpty, !title.isEmpty, bundle == "com.spotify.client", SpotifyConnect.shared.connected {
                items = SpotifyConnect.shared.queue(after: title) ?? []
            }
            var info: PlaylistInfo?
            let can = items.isEmpty && !title.isEmpty && PlaylistSource.supports(bundle)
            if can, allowed {
                info = PlaylistSource.load(bundle: bundle, title: title)
                if let i = info { items = Self.items(i, title: title, artist: artist) }
            }
            DispatchQueue.main.async {
                guard t == self.token else { return }
                self.loading = false
                self.canOffer = can && !allowed
                self.list = info
                if items != self.upNext { withAnimation(Anim.tab) { self.upNext = items } }
                guard var i = info, i.shuffled == nil else { return }
                self.queue.async {
                    guard let s = PlaylistSource.spotifyShuffling() else { return }
                    i.shuffled = s
                    let next = Self.items(i, title: title, artist: artist)
                    DispatchQueue.main.async {
                        guard t == self.token else { return }
                        self.list = i
                        if next != self.upNext { withAnimation(Anim.tab) { self.upNext = next } }
                    }
                }
            }
        }
    }

    /// Liga a leitura da lista (botão no próprio cartão).
    func enableList() { Prefs.shared.onlineQueue = true; canOffer = false; refresh() }

    /// As próximas a partir da atual; no aleatório, ou se a atual não está na lista, a lista inteira.
    static func items(_ i: PlaylistInfo, title: String, artist: String) -> [QueueItem] {
        let now = i.current ?? i.tracks.firstIndex { same($0.title, title) && (artist.isEmpty || $0.artist.isEmpty || $0.artist.localizedCaseInsensitiveContains(first(artist))) }
            ?? i.tracks.firstIndex { same($0.title, title) }
        let ordered = now != nil && i.shuffled == false && !i.related
        return i.tracks.enumerated().compactMap { n, t in
            if let now, ordered ? n <= now : n == now { return nil }
            return QueueItem(id: "l\(n)" + t.key, offset: ordered ? n - now! : 0, title: t.title, artist: t.artist, artwork: nil, image: t.image, key: t.key)
        }
    }
    private static func same(_ a: String, _ b: String) -> Bool { a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    private static func first(_ a: String) -> String { a.components(separatedBy: ",")[0].trimmingCharacters(in: .whitespaces) }

    /// Pula até a música escolhida (avança N faixas, o que funciona em qualquer player).
    func play(_ i: QueueItem) {
        if let k = i.key, let l = list { Haptics.tap(); PlaylistSource.play(k, in: l.player); return }
        guard i.offset > 0, i.offset <= 30 else { return }
        Haptics.tap()
        NowPlayingService.shared.send("skip:\(i.offset)")
    }
}
