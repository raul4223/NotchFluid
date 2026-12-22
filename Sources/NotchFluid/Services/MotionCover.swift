import SwiftUI
import AppKit
import AVFoundation

/// Capas animadas do Apple Music no player em tela cheia, para qualquer player: acha o álbum (o app Música informa qual é;
/// nos outros, pela busca pública do iTunes) e lê o vídeo da página pública do álbum. Nem todo álbum tem.
/// O arquivo (uns 8 MB) é baixado uma vez e fica na pasta de caches, com limite.
final class MotionCover: ObservableObject {
    static let shared = MotionCover()
    @Published private(set) var file: URL?
    private var known: [String: URL?] = [:]
    private var key = ""
    private var task: Task<Void, Never>?
    private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("NotchFluid/Capas")
    private static let region = (Locale.current.region?.identifier ?? "BR").lowercased()

    func update() {
        let p = NowPlayingService.shared
        guard Prefs.shared.motionCover, p.hasTrack, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { stop(); return }
        let title = p.title, artist = p.artist, album = p.album
        let id = CommandLine.arguments.firstIndex(of: "--motion-album").map { CommandLine.arguments[$0 + 1] } ?? p.albumID      // teste
        let k = id.isEmpty ? [title, artist, album].joined(separator: "|") : id
        guard k != key else { return }
        key = k
        task?.cancel()
        if let c = known[k] { file = c; return }
        file = nil
        task = Task {
            let r = await Self.find(id: id, title: title, artist: artist, album: album)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self.key == k else { return }
                if case .success(let u) = r { self.known[k] = .some(u); self.file = u }
                else { self.key = "" }                         // sem rede: tenta de novo na próxima
            }
        }
    }
    func stop() { task?.cancel(); key = ""; file = nil }

    // MARK: busca

    private static func find(id: String, title: String, artist: String, album: String) async -> Result<URL?, Error> {
        do {
            var a = id
            if a.isEmpty { a = try await albumID(title: title, artist: artist, album: album) ?? "" }
            guard !a.isEmpty, a.allSatisfy(\.isNumber) else { return .success(nil) }
            let f = folder.appendingPathComponent(a + ".mp4")
            if FileManager.default.fileExists(atPath: f.path) {
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: f.path)
                return .success(f)
            }
            let page = try await text("https://music.apple.com/\(region)/album/\(a)")
            guard let m = page.flatMap(square), let v = try await text(m).flatMap(variant), let part = try await text(v).flatMap({ media($0, base: v) }) else { return .success(nil) }
            let (tmp, resp) = try await session.download(from: part)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return .success(nil) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: f)
            try FileManager.default.moveItem(at: tmp, to: f)
            trim()
            return .success(f)
        } catch { return .failure(error) }
    }

    /// Só aceita quando título e artista batem, para não pôr a capa de outra música.
    private static func albumID(title: String, artist: String, album: String) async throws -> String? {
        let main = artist.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.trimmingCharacters(in: .whitespaces) ?? artist
        let t = LyricsService.clean(title)
        guard !main.isEmpty, !t.isEmpty else { return nil }
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: main + " " + t), .init(name: "entity", value: "song"),
                        .init(name: "country", value: region), .init(name: "limit", value: "15")]
        guard let s = try await text(c.url!.absoluteString), let o = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { return nil }
        return pick((o["results"] as? [[String: Any]]) ?? [], title: t, artist: main, album: album)
    }
    static func pick(_ r: [[String: Any]], title: String, artist: String, album: String) -> String? {
        func n(_ s: Any?) -> String {
            (s as? String ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]| - .*$"#, with: "", options: .regularExpression)
                .filter { $0.isLetter || $0.isNumber }
        }
        let ok = r.filter { n($0["trackName"]) == n(title) && n($0["artistName"]).contains(n(artist)) }
        let best = ok.first { !album.isEmpty && n($0["collectionName"]) == n(album) } ?? ok.first
        return (best?["collectionId"] as? Int).map(String.init)
    }

    /// Página do álbum → lista do vídeo quadrado.
    static func square(_ html: String) -> String? {
        guard let a = html.range(of: "\"motionDetailSquare\""),
              let r = html.range(of: #"https://[A-Za-z0-9./_-]+\.m3u8"#, options: .regularExpression, range: a.upperBound..<html.endIndex) else { return nil }
        return apple(String(html[r]))
    }
    /// 1080 × 1080 em HEVC, a melhor até 4 Mbps.
    static func variant(_ m: String) -> String? {
        let l = lines(m)
        return zip(l, l.dropFirst()).compactMap { a, b -> (Int, String)? in
            guard a.hasPrefix("#EXT-X-STREAM-INF"), a.contains("hvc1"), a.contains("RESOLUTION=1080x1080"),
                  let r = a.range(of: #"[:,]BANDWIDTH=\d+"#, options: .regularExpression), let bw = Int(a[r].split(separator: "=")[1]), let u = apple(b) else { return nil }
            return (bw, u)
        }.filter { $0.0 < 5_000_000 }.max { $0.0 < $1.0 }?.1
    }
    /// A versão inteira é um arquivo só, lido em pedaços.
    static func media(_ m: String, base: String) -> URL? {
        let f = Set(lines(m).filter { !$0.hasPrefix("#") })
        guard f.count == 1, let u = URL(string: f.first!, relativeTo: URL(string: base))?.absoluteURL else { return nil }
        return apple(u.absoluteString).flatMap(URL.init(string:))
    }
    private static func lines(_ s: String) -> [String] { s.components(separatedBy: .newlines).filter { !$0.isEmpty } }
    private static func apple(_ s: String) -> String? {
        guard let u = URL(string: s), u.scheme == "https", u.host?.hasSuffix(".apple.com") == true else { return nil }
        return s
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 12
        return URLSession(configuration: c)
    }()
    private static func text(_ s: String) async throws -> String? {
        guard let u = URL(string: s) else { return nil }
        var r = URLRequest(url: u)
        r.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
        let (d, resp) = try await session.data(for: r)
        return (resp as? HTTPURLResponse)?.statusCode == 200 ? String(decoding: d, as: UTF8.self) : nil
    }
    /// Guarda as 25 capas usadas por último.
    private static func trim() {
        let k: Set<URLResourceKey> = [.contentModificationDateKey]
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: k))?.contentModificationDate ?? .distantPast }
        let f = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(k))) ?? []).filter { $0.pathExtension == "mp4" }
        for u in f.sorted(by: { date($0) > date($1) }).dropFirst(25) { try? FileManager.default.removeItem(at: u) }
    }
}

/// O vídeo da capa em repetição, com a borda direita se dissolvendo no fundo. Decodificado e composto pela GPU.
struct MotionCoverView: NSViewRepresentable {
    let file: URL
    let playing: Bool
    var centered = false          // some dos dois lados

    final class V: NSView {
        let player = AVQueuePlayer(), pl = AVPlayerLayer(), fade = CAGradientLayer()
        var looper: AVPlayerLooper?, obs: NSKeyValueObservation?
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        func setFade(_ centered: Bool) {
            fade.colors = [centered ? 0 : 1, 1, 1, 0.45, 0].map { NSColor.black.withAlphaComponent($0).cgColor }
            fade.locations = centered ? [0, 0.07, 0.93, 0.965, 1] : [0, 0.2, 0.55, 0.8, 1]
        }
        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            pl.frame = bounds; fade.frame = bounds
            CATransaction.commit()
        }
    }
    func makeNSView(context: Context) -> V {
        let v = V()
        v.wantsLayer = true
        v.player.isMuted = true
        v.player.allowsExternalPlayback = false
        v.player.preventsDisplaySleepDuringVideoPlayback = false
        v.looper = AVPlayerLooper(player: v.player, templateItem: AVPlayerItem(url: file))
        v.pl.player = v.player
        v.pl.videoGravity = .resizeAspectFill
        v.fade.startPoint = CGPoint(x: 0, y: 0.5); v.fade.endPoint = CGPoint(x: 1, y: 0.5)
        v.setFade(centered)
        v.layer?.mask = v.fade
        v.layer?.addSublayer(v.pl)
        v.layer?.opacity = 0
        // aparece por cima da capa parada quando o primeiro quadro está pronto
        v.obs = v.pl.observe(\.isReadyForDisplay) { [weak v] l, _ in
            guard l.isReadyForDisplay else { return }
            DispatchQueue.main.async {
                guard let layer = v?.layer, layer.opacity == 0 else { return }
                let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.toValue = 1; a.duration = 0.8
                layer.opacity = 1; layer.add(a, forKey: "in")
            }
        }
        if playing { v.player.play() }
        return v
    }
    func updateNSView(_ v: V, context: Context) { v.setFade(centered); playing ? v.player.play() : v.player.pause() }
    static func dismantleNSView(_ v: V, coordinator: ()) { v.obs = nil; v.looper?.disableLooping(); v.player.pause(); v.player.removeAllItems() }
}
