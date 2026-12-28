import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers

/// Imagens e animações dos aparelhos da Apple que o próprio macOS traz (as mesmas do aviso de conexão e dos Ajustes de
/// Bluetooth), escolhidas pelo código do produto. São lidas do sistema na hora; nada é copiado para o app.
/// Se uma versão do macOS mudar esses arquivos de lugar, quem chama cai no símbolo de sempre.
enum DeviceArt {
    /// Código especial para o próprio Mac.
    static let mac = -1
    private static let banners = "/System/Library/CoreServices/BluetoothUIService.app/Contents/Resources/"
    private static let icons = "/System/Library/PrivateFrameworks/CoreBluetoothUI.framework/Versions/A/Resources/"
    /// Modelos que mudam só o estojo ou o conector e por isso usam a animação de outro.
    private static let sameMovie = [0x2024: 0x2014, 0x201B: 0x2019, 0x201C: 0x2019, 0x201E: 0x2019, 0x2020: 0x2019]
    private static var stills: [Int: NSImage?] = [:]
    private static var movies: [Int: URL?] = [:]

    /// Giro de 360° com fundo transparente.
    static func movie(_ product: Int) -> URL? {
        if let c = movies[product] { return c }
        let p = sameMovie[product] ?? product, dir = "\(banners)Banner-PID-\(p)-mov"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir))?.filter { $0.hasSuffix("Loop.mov") }.sorted() ?? []
        let name = files.first { $0 == "Banner-PID-\(p)-Loop.mov" } ?? files.first { $0.contains("default") } ?? files.first
        let u = name.map { URL(fileURLWithPath: dir + "/" + $0) }
        movies[product] = .some(u)
        return u
    }

    static func still(_ product: Int) -> NSImage? {
        if let c = stills[product] { return c }
        let i = product == mac ? macIcon() : (movie(product).flatMap(firstFrame) ?? tableIcon(product))
        stills[product] = .some(i)
        return i
    }

    private static func firstFrame(_ u: URL) -> NSImage? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: u))
        guard let c = try? g.copyCGImage(at: .zero, actualTime: nil) else { return nil }
        return NSImage(cgImage: c, size: NSSize(width: c.width / 2, height: c.height / 2))
    }

    /// Tabela "código do produto → imagem" do sistema (mouse, teclado, trackpad e fones sem animação).
    private static let table: [String: [String: Any]] = {
        var t: [String: [String: Any]] = [:]
        for f in (try? FileManager.default.contentsOfDirectory(atPath: icons)) ?? [] where f.hasPrefix("AssetPaths") && f.hasSuffix(".plist") {
            guard let d = FileManager.default.contents(atPath: icons + f),
                  let o = (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any] else { continue }
            for (k, v) in o { if let v = v as? [String: Any] { t[k.uppercased()] = v } }
        }
        return t
    }()
    private static func tableIcon(_ product: Int) -> NSImage? {
        var e = table[String(format: "0X%04X", product)]
        if let c = e?["Clone"] as? String { e = table[c.uppercased()] }
        guard let n = e?["ImageName"] as? String, !n.contains("/") else { return nil }
        return NSImage(contentsOfFile: ((e?["Bundle"] as? String).map { $0 + "/Contents/Resources/" } ?? icons) + n)
    }

    /// Ícone do modelo exato deste Mac, na cor dele. O sistema registra "modelo@ECOLOR=cor"; sem a cor, vale o do modelo.
    private static func macIcon() -> NSImage? {
        var n = 0
        sysctlbyname("hw.model", nil, &n, nil, 0)
        var b = [CChar](repeating: 0, count: max(n, 1))
        sysctlbyname("hw.model", &b, &n, nil, 0)
        let model = String(cString: b)
        for tag in [macColor().map { "\(model)@ECOLOR=\($0)" }, model].compactMap({ $0 }) {
            if let t = UTType(tag: tag, tagClass: UTTagClass(rawValue: "com.apple.device-model-code"), conformingTo: nil), !t.isDynamic {
                return NSWorkspace.shared.icon(for: t)
            }
        }
        return nil
    }

    private static func macColor() -> String? {
        typealias Answer = @convention(c) (CFString) -> Unmanaged<CFTypeRef>?
        guard let h = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_NOW), let s = dlsym(h, "MGCopyAnswer"),
              let v = unsafeBitCast(s, to: Answer.self)("DeviceEnclosureColor" as CFString)?.takeRetainedValue() else { return nil }
        return (v as? String) ?? (v as? NSNumber)?.stringValue
    }
}

/// O aparelho de verdade; gira uma volta quando `spin` liga. Sem imagem no sistema, mostra o símbolo.
struct DeviceArtView: View {
    let product: Int?
    let icon: String
    var size: CGFloat = 26
    var tint: Color = .white.opacity(0.85)
    var spin = false
    @LState private var playing = false

    var body: some View {
        Group {
            if let p = product, let still = DeviceArt.still(p) {
                ZStack {
                    Image(nsImage: still).resizable().interpolation(.high).scaledToFit().opacity(playing ? 0 : 1)
                    if spin, let m = DeviceArt.movie(p) { SpinPlayer(url: m, showing: $playing).id(m) }
                }
                .onChange(of: spin) { _, s in if !s { playing = false } }
            } else {
                Image(systemName: icon).font(.system(size: size * 0.5, weight: .medium)).foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Uma volta da animação, decodificada pela GPU e composta fora do SwiftUI. Some ao terminar (o último quadro é igual ao primeiro).
private struct SpinPlayer: NSViewRepresentable {
    let url: URL
    @Binding var showing: Bool

    final class V: NSView {
        let player = AVPlayer(), pl = AVPlayerLayer()
        var obs: NSKeyValueObservation?, end: NSObjectProtocol?
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); pl.frame = bounds }
    }
    func makeNSView(context: Context) -> V {
        let v = V(), show = $showing
        v.wantsLayer = true
        v.player.isMuted = true
        v.player.allowsExternalPlayback = false
        v.player.preventsDisplaySleepDuringVideoPlayback = false
        let item = AVPlayerItem(url: url)
        v.player.replaceCurrentItem(with: item)
        v.pl.player = v.player
        v.pl.videoGravity = .resizeAspect
        v.pl.pixelBufferAttributes = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]   // mantém a transparência
        v.layer?.addSublayer(v.pl)
        v.obs = v.pl.observe(\.isReadyForDisplay) { l, _ in if l.isReadyForDisplay { DispatchQueue.main.async { show.wrappedValue = true } } }
        v.end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak v] _ in
            show.wrappedValue = false
            v?.isHidden = true
        }
        v.player.play()
        return v
    }
    func updateNSView(_ v: V, context: Context) {}
    static func dismantleNSView(_ v: V, coordinator: ()) {
        v.obs = nil
        if let e = v.end { NotificationCenter.default.removeObserver(e) }
        v.player.pause(); v.player.replaceCurrentItem(with: nil)
    }
}
