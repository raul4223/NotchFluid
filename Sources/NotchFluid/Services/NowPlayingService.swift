import SwiftUI
import AppKit
import CoreImage

/// "Tocando agora" de QUALQUER app via ponte MediaRemote (MediaBridge/nf_media.m, rodada pelo /usr/bin/perl).
final class NowPlayingService: ObservableObject {
    static let shared = NowPlayingService()
    @Published var title = ""
    @Published var artist = ""
    @Published var isPlaying = false
    @Published var artwork: NSImage?
    @Published var artworkColor = Color.white
    @Published var hasTrack = false
    @Published var sourceBundleID = ""
    @Published var sourceIcon: NSImage?
    @Published var isVideo = false
    /// tocando agora, ou pausado há menos de 3 s (asas seguram um pouco)
    @Published var activeTrack = false
    /// Posição da reprodução: `anchorElapsed` segundos no instante `anchorDate`, andando a `rate`.
    var anchorElapsed: Double = 0
    var anchorDate = Date()
    var rate: Double = 0
    var duration: Double = 0
    var album = ""
    /// Quanto o app do Spotify corta da duração por causa do crossfade; nil nos outros players.
    private(set) var cut: Double?
    /// A identidade da música que está tocando, igual em qualquer player.
    var key: TrackKey { TrackKey(title: title, artist: artist, album: album, duration: duration, cut: cut) }
    /// Álbum no Apple Music (só o app Música informa).
    private(set) var albumID = ""
    /// Selo do formato que está tocando ("Dolby Atmos", "Lossless"…), quando o player informa.
    @Published private(set) var quality: String?
    private static let testQuality = CommandLine.arguments.firstIndex(of: "--quality").map { CommandLine.arguments[$0 + 1] }      // teste
    /// O que o macOS diz do formato → nome que a Apple usa.
    static func quality(_ f: [String: Any]) -> String? {
        func s(_ k: String) -> String { f[k].map { "\($0)" } ?? "" }
        func n(_ k: String) -> Double { Double(s(k)) ?? 0 }
        // o codec vem como número de quatro letras
        let c = UInt32(exactly: n("codec")) ?? 0, codec = String([24, 16, 8, 0].compactMap { sh in UnicodeScalar(UInt8((c >> UInt32(sh)) & 0xFF)) }.map(Character.init)).lowercased()
        let all = (s("groupID") + " " + s("channelLayout")).lowercased()
        if all.contains("atmos") || codec == "ec+3" || codec == "qc+3" { return "Dolby Atmos" }
        if ["ec-3", "ac-3", "qec3", "qac3"].contains(codec) { return "Dolby Audio" }
        if all.contains("lossless") || codec == "alac" || codec == "qlac" || codec == "flac" {
            let rate = n("sampleRate") > 1000 ? n("sampleRate") / 1000 : n("sampleRate")
            return rate > 48 ? "Hi-Res Lossless" : "Lossless"
        }
        return nil
    }
    /// Posição atual estimada (s).
    func position(at now: Date = Date()) -> Double {
        let p = anchorElapsed + (isPlaying ? now.timeIntervalSince(anchorDate) * max(rate, 0) : 0)
        return duration > 0 ? min(max(p, 0), duration) : max(p, 0)
    }

    private static let browserPrefixes = ["com.google.Chrome", "com.apple.Safari", "org.mozilla.firefox", "company.thebrowser.Browser",
                                          "com.microsoft.edgemac", "com.brave.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
                                          "org.chromium.Chromium", "com.apple.WebKit"]
    private static let videoPrefixes = ["com.apple.QuickTimePlayerX", "com.colliderli.iina", "org.videolan.vlc", "com.apple.TV"]
    private let queue = DispatchQueue(label: "notchfluid.nowplaying", qos: .utility)
    private var proc: Process?
    private var buffer = Data()
    private var lastRestart = Date.distantPast
    private var stopped = false
    private var lastApp = ""
    private var hideWork: DispatchWorkItem?
    private var artSource = "", artGone: DispatchWorkItem?

    /// Ao pular um trecho, o player passa uns 2 s avisando a mesma música sem capa: a atual fica, e só sai se ela não
    /// voltar. `source` nil = o aviso não falou da capa; vazio = disse que não tem.
    private func setArtwork(_ art: NSImage?, _ color: Color?, source: String?, sameTrack: Bool) {
        if let art, let source {
            artGone?.cancel(); artGone = nil
            if sameTrack, source == artSource, artwork != nil { return }       // a mesma de volta: não refaz a transição
            artSource = source; artwork = art; if let color { artworkColor = color }
            LyricFollower.log("capa nova")
        } else if !hasTrack || (source != nil || artGone != nil) && !sameTrack {
            clearArtwork()
        } else if source != nil, artwork != nil, artGone == nil {
            let w = DispatchWorkItem { [weak self] in self?.clearArtwork() }
            artGone = w; DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
        }
    }
    private func clearArtwork() {
        artGone?.cancel(); artGone = nil; artSource = ""
        if artwork != nil { artwork = nil; LyricFollower.log("capa apagada") }
    }

    private var res: URL? { Bundle.main.resourceURL }

    func start() {
        guard proc == nil, !stopped else { return }
        guard let res else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [res.appendingPathComponent("run.pl").path, res.appendingPathComponent("libnf_media.dylib").path, "nf_stream"]
        let out = Pipe()
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self else { return }
            self.queue.async { self.consume(d) }
        }
        p.terminationHandler = { [weak self] _ in
            guard let self else { return }
            out.fileHandleForReading.readabilityHandler = nil
            self.queue.async {
                self.proc = nil
                guard !self.stopped else { return }
                let wait = max(2, 2 - Date().timeIntervalSince(self.lastRestart))
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self.start() }
            }
        }
        do { try p.run(); proc = p; lastRestart = Date() } catch { proc = nil }
    }

    func stop() {
        stopped = true
        proc?.terminate()
    }

    // MARK: - parse (fila utility)

    private func consume(_ d: Data) {
        if d.isEmpty { return }
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard !line.isEmpty, let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            handle(o)
        }
    }

    private func handle(_ o: [String: Any]) {
        let title = o["title"] as? String ?? ""
        let artist = o["artist"] as? String ?? ""
        let playing = o["playing"] as? Bool ?? false
        let app = o["app"] as? String ?? ""
        var bundleID = ""
        var icon: NSImage?
        if !app.isEmpty {
            bundleID = Bundle(url: URL(fileURLWithPath: app))?.bundleIdentifier ?? ""
            if app != lastApp { icon = NSWorkspace.shared.icon(forFile: app) }
        }
        var art: NSImage?
        var color: Color?
        if let b64 = o["artwork"] as? String, !b64.isEmpty, let data = Data(base64Encoded: b64), let img = NSImage(data: data) {
            art = img
            color = Self.averageColor(of: img)
        }
        let hasTrack = !title.isEmpty
        let album = o["album"] as? String ?? ""
        let duration = (o["duration"] as? Double) ?? 0
        let browser = Self.browserPrefixes.contains { bundleID.hasPrefix($0) }
        let cut = bundleID == "com.spotify.client" ? SpotifyCut.current() : nil
        let elapsed = (o["elapsed"] as? Double) ?? 0
        let rate = (o["rate"] as? Double) ?? (playing ? 1 : 0)
        let ts = (o["ts"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? Date()
        // "artwork": "" = a ponte avisou que a mídia atual não tem capa → limpar a capa antiga
        let artSource = art != nil ? o["artwork"] as? String : (o["artwork"] as? String).map { _ in "" }
        DispatchQueue.main.async {
            let video = browser ? !WebMusic.isMusic(title: title, artist: artist, album: album) : Self.videoPrefixes.contains { bundleID.hasPrefix($0) }
            let sameTrack = self.title == title && self.artist == artist
            if !sameTrack {
                QueueService.shared.trackChanged(title: title, artist: artist, previous: (self.title, self.artist, self.artwork))
            }
            let quality = Self.testQuality ?? (o["format"] as? [String: Any]).flatMap(Self.quality)
            if self.quality != quality { self.quality = quality }
            if self.title != title { self.title = title }
            if self.artist != artist { self.artist = artist }
            if self.isPlaying != playing { self.isPlaying = playing }
            if self.hasTrack != hasTrack { self.hasTrack = hasTrack }
            if self.sourceBundleID != bundleID { self.sourceBundleID = bundleID }
            if self.isVideo != video { self.isVideo = video }
            if let icon { self.sourceIcon = icon; self.lastApp = app }
            self.setArtwork(art, color, source: artSource, sameTrack: sameTrack)
            self.album = album; self.duration = duration; self.cut = cut
            self.albumID = o["albumID"].map { "\($0)" }.flatMap { $0 == "0" ? nil : $0 } ?? ""
            self.anchorElapsed = elapsed; self.anchorDate = ts; self.rate = rate
            NotificationCenter.default.post(name: .nfPlayback, object: nil)
            LyricsService.shared.update(title: title, artist: artist, album: album, duration: duration, cut: cut)
            LyricFollower.shared.update()               // depois da letra: precisa valer para a mesma música
            self.updateActive()
            guard browser, video, hasTrack else { return }
            WebMusic.checkTab(bundleID, title: title, artist: artist) {     // sem álbum: a aba ainda pode ser de um serviço de música
                guard self.title == title, self.artist == artist, self.sourceBundleID == bundleID, self.isVideo else { return }
                self.isVideo = false; LyricFollower.shared.update()
            }
        }
    }

    private func updateActive() {
        let want = isPlaying && hasTrack
        if want {
            hideWork?.cancel(); hideWork = nil
            if !activeTrack { withAnimation(Anim.peek) { activeTrack = true } }
        } else if activeTrack, hideWork == nil {
            // pausou: mantém as asas por 3 s
            let w = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.hideWork = nil
                if !(self.isPlaying && self.hasTrack) { withAnimation(Anim.close) { self.activeTrack = false } }
            }
            hideWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
        }
    }

    /// Cor média da capa (1×1 via CIAreaAverage), clareada se escura demais.
    private static func averageColor(of img: NSImage) -> Color {
        guard let tiff = img.tiffRepresentation, let ci = CIImage(data: tiff) else { return .white }
        let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)])
        guard let out = f?.outputImage else { return .white }
        var px = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(out, toBitmap: &px, rowBytes: 4,
                                                                   bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                                                                   format: .RGBA8, colorSpace: nil)
        var r = Double(px[0]) / 255, g = Double(px[1]) / 255, b = Double(px[2]) / 255
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        if lum < 0.35 {                       // clareia misturando com branco
            let t = (0.35 - lum) / max(1 - lum, 0.01) + 0.15
            r += (1 - r) * t; g += (1 - g) * t; b += (1 - b) * t
        }
        return Color(red: r, green: g, blue: b)
    }

    /// Vai para um ponto da música. Atualiza a posição na hora; a ponte confirma em seguida.
    func seek(to seconds: Double) {
        let s = duration > 0 ? min(max(seconds, 0), duration) : max(seconds, 0)
        anchorElapsed = s; anchorDate = Date()
        objectWillChange.send()
        send("seek:\(s)")
    }

    /// Roda uma função da ponte que responde uma vez e devolve o que ela imprimiu (fora da main).
    func bridge(_ fn: String) -> Data? {
        guard let res else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [res.appendingPathComponent("run.pl").path, res.appendingPathComponent("libnf_media.dylib").path, fn]
        let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return d
    }

    /// "toggle" | "play" | "pause" | "next" | "previous" | "shuffle" | "repeat" | "seek:<s>" | "skip:<n>"
    func send(_ cmd: String) {
        guard let res else { return }
        queue.async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            p.arguments = [res.appendingPathComponent("run.pl").path, res.appendingPathComponent("libnf_media.dylib").path, "nf_send"]
            var env = ProcessInfo.processInfo.environment; env["NF_CMD"] = cmd
            p.environment = env
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try? p.run(); p.waitUntilExit()
        }
    }
}

extension Notification.Name { static let nfPlayback = Notification.Name("nfPlayback") }
