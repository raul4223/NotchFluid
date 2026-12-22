import AppKit

final class TrayStore: ObservableObject {
    static let shared = TrayStore()
    @Published private(set) var items: [URL] = []

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchFluid", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("tray.plist")
    }

    init() { load() }

    func add(_ urls: [URL]) {
        var changed = false
        for u in urls where !items.contains(u) { items.append(u); changed = true }
        if changed {
            save()
            let names = urls.map(\.lastPathComponent)
            NotificationLog.shared.add(icon: "tray.and.arrow.down.fill", color: "5AA6FF",
                                       title: names.count == 1 ? L("Arquivo na Bandeja") : L("\(names.count) arquivos na Bandeja"),
                                       subtitle: names.prefix(3).joined(separator: ", "))
        }
    }
    func remove(_ url: URL) { items.removeAll { $0 == url }; save() }
    func clear() { items.removeAll(); save() }

    private func save() {
        let datas = items.compactMap { try? $0.bookmarkData() }
        if let d = try? PropertyListSerialization.data(fromPropertyList: datas, format: .binary, options: 0) {
            try? d.write(to: fileURL)
        }
    }
    private func load() {
        guard let d = try? Data(contentsOf: fileURL),
              let arr = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [Data] else { return }
        items = arr.compactMap { data in
            var stale = false
            guard let u = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
            return FileManager.default.fileExists(atPath: u.path) ? u : nil
        }
    }
}
