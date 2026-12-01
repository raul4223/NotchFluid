import AppKit

/// Persistência RTF das 3 páginas em ~/Library/Application Support/NotchFluid/notes-<n>.rtf (debounce 0,5s).
final class NotesStore {
    static let shared = NotesStore()
    static let defaultFont = NSFont.systemFont(ofSize: 13)
    static var defaultAttributes: [NSAttributedString.Key: Any] {
        [.font: defaultFont, .foregroundColor: NSColor.white]
    }
    private var work: [Int: DispatchWorkItem] = [:]

    private var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchFluid", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private func url(_ n: Int) -> URL { dir.appendingPathComponent("notes-\(n).rtf") }

    func load(_ n: Int) -> NSAttributedString {
        guard let data = try? Data(contentsOf: url(n)),
              let a = NSAttributedString(rtf: data, documentAttributes: nil) else {
            return NSAttributedString(string: "", attributes: Self.defaultAttributes)
        }
        return a
    }

    func schedule(_ n: Int, _ text: NSAttributedString) {
        work[n]?.cancel()
        let copy = NSAttributedString(attributedString: text)
        let w = DispatchWorkItem { [weak self] in self?.write(n, copy) }
        work[n] = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    func saveNow(_ n: Int, _ text: NSAttributedString) {
        work[n]?.cancel(); work[n] = nil
        write(n, text)
    }

    private func write(_ n: Int, _ text: NSAttributedString) {
        let range = NSRange(location: 0, length: text.length)
        if let data = text.rtf(from: range, documentAttributes: [:]) { try? data.write(to: url(n)) }
    }
}
