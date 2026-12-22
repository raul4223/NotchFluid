import SwiftUI
import AppKit
import Quartz
import QuickLookThumbnailing
import UniformTypeIdentifiers
import ImageIO

/// Miniaturas do Quick Look com cache (chave: caminho + data + tamanho).
enum Thumbnails {
    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 120; return c }()
    static func key(_ u: URL, _ s: CGFloat) -> NSString {
        let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        return "\(u.path)|\(d)|\(s)" as NSString
    }
    static func cached(_ k: NSString) -> NSImage? { cache.object(forKey: k) }
    static func load(_ u: URL, _ s: CGFloat) async -> NSImage? {
        let k = key(u, s)
        if let c = cache.object(forKey: k) { return c }
        let r = QLThumbnailGenerator.Request(fileAt: u, size: CGSize(width: s, height: s), scale: 2, representationTypes: .thumbnail)
        guard let t = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: r) else { return nil }
        cache.setObject(t.nsImage, forKey: k)
        return t.nsImage
    }
}

/// Prévia do arquivo. Sem miniatura: apps, pastas e discos usam o próprio ícone; o resto ganha um cartão
/// com a cor e o símbolo do tipo (em vez da folha branca vazia do sistema).
struct FileThumb: View {
    let url: URL
    var size: CGFloat = 54
    @LState private var image: NSImage?

    private var systemIcon: Bool {
        let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentTypeKey])
        if v?.isDirectory == true { return true }
        return v?.contentType.map { $0.conforms(to: .diskImage) || $0.conforms(to: .application) || $0.identifier == "com.apple.installer-package-archive" } ?? false
    }
    var body: some View {
        Group {
            if let i = image ?? Thumbnails.cached(Thumbnails.key(url, size)) {
                Image(nsImage: i).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.1, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: size * 0.1, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.6).aspectRatio(i.size.width / max(i.size.height, 1), contentMode: .fit))
            } else if systemIcon { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() }
            else { GenericFileTile(ext: url.pathExtension, size: size) }
        }
        .frame(width: size, height: size)
        .task(id: url) { if !systemIcon { image = await Thumbnails.load(url, size) } }
    }
}

struct GenericFileTile: View {
    let ext: String
    var size: CGFloat = 54
    private var look: (String, Color) {
        let e = ext.lowercased(), t = UTType(filenameExtension: e)
        func isA(_ u: UTType) -> Bool { t?.conforms(to: u) == true }
        if isA(.pdf) { return ("doc.richtext.fill", Color(red: 1, green: 0.36, blue: 0.33)) }
        if isA(.image) { return ("photo.fill", Color(red: 0.35, green: 0.75, blue: 1)) }
        if isA(.movie) { return ("film.fill", Color(red: 0.72, green: 0.5, blue: 1)) }
        if isA(.audio) { return ("waveform", Color(red: 1, green: 0.42, blue: 0.62)) }
        if isA(.archive) || ["zip", "rar", "7z", "gz", "tar", "xz"].contains(e) { return ("archivebox.fill", Color(red: 1, green: 0.72, blue: 0.3)) }
        if isA(.sourceCode) || isA(.json) || ["ts", "tsx", "jsx", "sh", "yml", "yaml", "toml"].contains(e) { return ("chevron.left.forwardslash.chevron.right", Color(red: 0.4, green: 0.88, blue: 0.7)) }
        if isA(.spreadsheet) || ["xls", "xlsx", "csv", "numbers"].contains(e) { return ("tablecells.fill", Color(red: 0.3, green: 0.85, blue: 0.45)) }
        if isA(.presentation) || ["ppt", "pptx", "key"].contains(e) { return ("rectangle.on.rectangle.angled", Color(red: 1, green: 0.58, blue: 0.3)) }
        if isA(.font) { return ("textformat", .white) }
        if isA(.text) || ["doc", "docx", "pages", "rtf"].contains(e) { return ("doc.text.fill", Color(red: 0.45, green: 0.65, blue: 1)) }
        return ("doc.fill", Color(white: 0.75))
    }
    var body: some View {
        let (icon, c) = look
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .fill(LinearGradient(colors: [c.opacity(0.34), c.opacity(0.16)], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).strokeBorder(c.opacity(0.35), lineWidth: 0.8))
            .overlay {
                VStack(spacing: size * 0.05) {
                    Image(systemName: icon).font(.system(size: size * 0.32, weight: .semibold)).foregroundStyle(c)
                    if size >= 38, !ext.isEmpty { Text(ext.uppercased().prefix(5)).font(.system(size: max(7, size * 0.16), weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.85)) }
                }
            }
            .frame(width: size, height: size)
    }
}

/// Ações de um arquivo (menu do botão direito em Downloads, Bandeja e Recanto).
struct FileMenu: View {
    let url: URL
    var remove: (() -> Void)? = nil
    var body: some View {
        Button(L("Abrir"), systemImage: "arrow.up.forward.square") { NSWorkspace.shared.open(url) }
        Menu(L("Abrir com"), systemImage: "square.grid.2x2") {
            let apps = NSWorkspace.shared.urlsForApplications(toOpen: url).prefix(12)
            ForEach(Array(apps), id: \.self) { a in
                Button { NSWorkspace.shared.open([url], withApplicationAt: a, configuration: .init()) } label: {
                    Label { Text(FileManager.default.displayName(atPath: a.path).replacingOccurrences(of: ".app", with: "")) } icon: { Image(nsImage: icon(a)) }
                }
            }
            if apps.isEmpty { Text(L("Nenhum app encontrado")) }
        }
        Button(L("Visualização Rápida"), systemImage: "eye") { FilePreview.shared.show(url) }
        Button(L("Mostrar no Finder"), systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        Divider()
        Button(L("Copiar"), systemImage: "doc.on.doc") { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([url as NSURL]) }
        Button(L("Copiar caminho"), systemImage: "link") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url.path, forType: .string) }
        ShareLink(L("Compartilhar…"), item: url)
        Button("AirDrop", systemImage: "airplay.audio") { airDrop([url]) }
        Divider()
        Button(L("Comprimir em ZIP"), systemImage: "archivebox") { FileActions.zip(url) }
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
            Menu(L("Converter imagem"), systemImage: "photo") {
                ForEach([("PNG", UTType.png), ("JPEG", .jpeg), ("HEIC", .heic)], id: \.0) { n, t in Button(n) { FileActions.convert(url, to: t) } }
            }
        }
        if !TrayStore.shared.items.contains(url) { Button(L("Guardar na Bandeja"), systemImage: "tray.and.arrow.down") { withAnimation(Anim.open) { TrayStore.shared.add([url]) } } }
        if let remove { Divider(); Button(L("Remover da Bandeja"), systemImage: "minus.circle", action: remove) }
    }
    private func icon(_ a: URL) -> NSImage { let i = NSWorkspace.shared.icon(forFile: a.path); i.size = NSSize(width: 16, height: 16); return i }
}

enum FileActions {
    /// Nome livre na mesma pasta: "arquivo.zip", "arquivo 2.zip"… (nunca sobrescreve).
    static func free(_ base: URL, _ ext: String) -> URL {
        let dir = base.deletingLastPathComponent(), name = base.deletingPathExtension().lastPathComponent
        var u = dir.appendingPathComponent("\(name).\(ext)"), n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = dir.appendingPathComponent("\(name) \(n).\(ext)"); n += 1 }
        return u
    }
    private static func report(_ ok: Bool, _ out: URL, _ verb: String) {
        DispatchQueue.main.async {
            if ok { NSWorkspace.shared.activateFileViewerSelecting([out]) }
            else { AlertCenter.shared.show(.info(icon: "exclamationmark.triangle.fill", colorHex: "FFB03A", title: L("Não deu para \(verb)"), detail: L("Confira se há espaço e permissão nessa pasta."))) }
        }
    }
    static func zip(_ url: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            let out = free(url, "zip"), p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", url.path, out.path]
            let ok = (try? p.run()) != nil; if ok { p.waitUntilExit() }
            report(ok && p.terminationStatus == 0, out, L("comprimir"))
        }
    }
    static func convert(_ url: URL, to t: UTType) {
        DispatchQueue.global(qos: .userInitiated).async {
            let out = free(url, t == .jpeg ? "jpg" : (t.preferredFilenameExtension ?? "img"))
            guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let d = CGImageDestinationCreateWithURL(out as CFURL, t.identifier as CFString, 1, nil) else { report(false, out, L("converter")); return }
            CGImageDestinationAddImageFromSource(d, s, 0, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
            report(CGImageDestinationFinalize(d), out, L("converter"))
        }
    }
}

/// Janela de prévia (Quick Look). Esc ou ⌘W fecha.
final class FilePreview {
    static let shared = FilePreview()
    private var window: NSWindow?
    func show(_ url: URL) {
        let w = window ?? {
            let w = SettingsNSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 600), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; window = w; w.center()
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak w] _ in
                (w?.contentView as? QLPreviewView)?.close(); w?.contentView = NSView()
            }
            return w
        }()
        guard let v = QLPreviewView(frame: w.contentLayoutRect, style: .normal) else { return }
        v.shouldCloseWithWindow = false
        v.previewItem = url as NSURL
        w.contentView = v; w.title = url.lastPathComponent
        NSApp.activate(); w.makeKeyAndOrderFront(nil)
    }
}

/// Arquivo em grade: arrastar para fora, duplo clique abre, botão direito mostra as ações.
struct FileTile: View {
    let url: URL
    var remove: (() -> Void)? = nil
    var onDragStart: () -> Void = {}
    @LState private var hovering = false
    var body: some View {
        VStack(spacing: 6) {
            FileThumb(url: url, size: 68)
            Text(url.lastPathComponent).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                .lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center).frame(width: 86, height: 26, alignment: .top)
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(hovering ? 0.09 : 0)))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { FilePreview.shared.show(url) } label: { Image(systemName: "eye.fill").font(.system(size: 9)).foregroundStyle(.white).frame(width: 20, height: 20).background(Circle().fill(.black.opacity(0.6))) }
                    .buttonStyle(.plain).padding(4).help(L("Visualização Rápida"))
            }
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Anim.peek) { hovering = h } }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { onDragStart(); return NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu { FileMenu(url: url, remove: remove) }
        .help(url.lastPathComponent)
    }
}

struct FileRow: View {
    let url: URL
    @LState private var hovering = false
    var body: some View {
        HStack(spacing: 8) {
            FileThumb(url: url, size: 26)
            Text(url.lastPathComponent).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.88)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(hovering ? 0.09 : 0)))
        .contentShape(Rectangle()).onHover { hovering = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu { FileMenu(url: url) }
    }
}
