import Foundation
import AppKit

/// Avisa quando um download termina. Acompanha a pasta Downloads por eventos (sem ficar varrendo).
/// Segue cada arquivo pelo inode: assim um `.crdownload` que vira o nome final conta como "terminou"
/// e renomear um arquivo antigo não conta.
final class DownloadWatcher {
    static let shared = DownloadWatcher()
    private let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    private let queue = DispatchQueue(label: "nf.downloads", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var known: [UInt64: String] = [:]               // inode → nome (só na fila)
    private var pending: Set<UInt64> = []
    private static let temp: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "opdownload", "aria2", "!ut"]

    func update() { Prefs.shared.alertDownloads ? start() : stop() }

    private func start() {
        guard source == nil else { return }
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: queue)
        s.setEventHandler { [weak self] in self?.scan(announce: true) }
        s.setCancelHandler { close(fd) }
        queue.async { self.scan(announce: false) }
        s.resume()
        source = s
    }
    private func stop() { source?.cancel(); source = nil; queue.async { self.known = [:]; self.pending = [] } }

    static func isTemporary(_ name: String) -> Bool {
        name.hasPrefix(".") || temp.contains((name as NSString).pathExtension.lowercased())
    }

    private func scan(announce: Bool) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var now: [UInt64: String] = [:]
        for n in names {
            var st = stat()
            guard lstat(folder.appendingPathComponent(n).path, &st) == 0 else { continue }
            now[UInt64(st.st_ino)] = n
        }
        if announce {
            for (ino, name) in now where !Self.isTemporary(name) {
                let before = known[ino]
                if before == nil || Self.isTemporary(before!) { settle(ino, name, lastSize: -1, tries: 0) }
            }
        }
        known = now
    }

    /// Espera o tamanho parar de mudar (o Firefox cria o arquivo final antes de terminar).
    private func settle(_ ino: UInt64, _ name: String, lastSize: Int64, tries: Int) {
        if tries == 0 { guard pending.insert(ino).inserted else { return } }
        let url = folder.appendingPathComponent(name)
        queue.asyncAfter(deadline: .now() + (tries == 0 ? 0.35 : 0.7)) {
            guard self.source != nil, FileManager.default.fileExists(atPath: url.path), tries < 1200 else { self.pending.remove(ino); return }
            let size = Self.size(of: url)
            let partner = FileManager.default.fileExists(atPath: url.path + ".part")
            if size > 0, size == lastSize, !partner {
                self.pending.remove(ino)
                DispatchQueue.main.async { AlertCenter.shared.show(.download(url: url, size: size)) }
            } else {
                self.settle(ino, name, lastSize: size, tries: tries + 1)
            }
        }
    }

    static func size(of url: URL) -> Int64 {
        var dir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &dir) else { return 0 }
        if !dir.boolValue { return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        var total: Int64 = 0, n = 0
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey])
        while let u = e?.nextObject() as? URL, n < 5000 {
            total += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0); n += 1
        }
        return max(total, 1)
    }
}
