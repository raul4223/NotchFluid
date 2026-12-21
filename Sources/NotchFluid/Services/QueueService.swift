import SwiftUI
import AppKit

struct QueueItem: Identifiable, Equatable {
    let id: String
    let offset: Int              // 1 = próxima
    let title: String
    let artist: String
    let artwork: NSImage?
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
        guard users > 0 else { upNext = []; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.refresh() }
    }

    func refresh() {
        token += 1
        let t = token
        loading = upNext.isEmpty
        queue.async {
            var items: [QueueItem] = []
            if let d = NowPlayingService.shared.bridge("nf_queue"),
               let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
                for o in a {
                    guard let off = o["offset"] as? Int, off > 0, let title = o["title"] as? String, !title.isEmpty else { continue }
                    let art = (o["artwork"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap(NSImage.init(data:))
                    items.append(QueueItem(id: (o["id"] as? String ?? title) + "#\(off)", offset: off, title: title,
                                           artist: o["artist"] as? String ?? "", artwork: art))
                }
            }
            DispatchQueue.main.async {
                guard t == self.token else { return }
                self.loading = false
                if items != self.upNext { withAnimation(Anim.tab) { self.upNext = items } }
            }
        }
    }

    /// Pula até a música escolhida (avança N faixas, o que funciona em qualquer player).
    func play(_ i: QueueItem) {
        guard i.offset > 0, i.offset <= 30 else { return }
        Haptics.tap()
        NowPlayingService.shared.send("skip:\(i.offset)")
    }
}
