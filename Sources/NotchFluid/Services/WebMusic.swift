import Foundation

/// Música ou vídeo no navegador? Os serviços de música na web (Spotify, YouTube Music, Apple Music…) informam o álbum; o
/// YouTube comum e os sites de vídeo não: o player do YouTube só preenche o álbum quando é o YouTube Music.
enum WebMusic {
    private static let hosts = ["open.spotify.com", "music.youtube.com", "music.apple.com", "music.amazon.", "deezer.com", "tidal.com", "qobuz.com", "soundcloud.com"]
    private static let queue = DispatchQueue(label: "nf.webmusic", qos: .utility)
    private static var last: (key: String, music: Bool)?              // só na main

    static func isMusic(title: String, artist: String, album: String) -> Bool {
        !album.isEmpty && !artist.isEmpty || last.map { $0.key == title + "|" + artist && $0.music } == true
    }

    /// Faixa sem álbum: vale o endereço da aba com o nome dela. Só com a leitura da lista ligada, que já usa as abas.
    /// Uma vez por música. `yes` é chamado na main.
    static func checkTab(_ bundle: String, title: String, artist: String, _ yes: @escaping () -> Void) {
        let key = title + "|" + artist
        guard Prefs.shared.onlineQueue, !artist.isEmpty, last?.key != key else { return }
        last = (key, false)
        queue.async {
            let music = belongs(PlaylistSource.tabs(bundle, containing: hosts), to: title)
            DispatchQueue.main.async { if last?.key == key { last = (key, music); if music { yes() } } }
        }
    }
    static func belongs(_ tabs: [(url: String, title: String)], to title: String) -> Bool {
        tabs.contains { t in
            guard !title.isEmpty, t.title.localizedCaseInsensitiveContains(title), let h = URL(string: t.url)?.host else { return false }
            return hosts.contains { $0.hasSuffix(".") ? h.hasPrefix($0) : h == $0 || h.hasSuffix("." + $0) }
        }
    }
}
