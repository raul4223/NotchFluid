import SwiftUI
import AppKit

enum AgentKind: String, CaseIterable, Identifiable {
    case claude, codex, antigravity, opencode
    var id: String { rawValue }
    var displayName: String { ["claude": "Claude", "codex": "Codex", "antigravity": "Antigravity", "opencode": "OpenCode"][rawValue]! }
    var color: Color {
        switch self {
        case .claude:      return Color(red: 0.85, green: 0.47, blue: 0.34)   // laranja do logo
        case .codex:       return Color(red: 0.30, green: 0.58, blue: 1.00)   // azul
        case .antigravity: return Color(red: 1.00, green: 0.80, blue: 0.20)   // amarelo
        case .opencode:    return Color(white: 0.62)                          // cinza
        }
    }
    var tintsLogo: Bool { self == .codex || self == .opencode }   // logo branco → pintar com `color`

    /// Pasta de dados lida pelo detector (só leitura).
    var dataPath: String {
        let h = NSHomeDirectory()
        switch self {
        case .claude:      return h + "/.claude/projects"
        case .codex:       return h + "/.codex/sessions"
        case .antigravity: return h + "/.gemini/antigravity"
        case .opencode:    return h + "/.local/share/opencode"
        }
    }
    var isDetected: Bool { FileManager.default.fileExists(atPath: dataPath) }
}

enum AgentImages {
    private static var cache: [AgentKind: NSImage] = [:]
    private static let lock = NSLock()
    static func image(_ k: AgentKind) -> NSImage? {
        lock.lock(); defer { lock.unlock() }
        if let i = cache[k] { return i }
        guard let url = Bundle.main.url(forResource: k.rawValue, withExtension: "png", subdirectory: "agents"),
              let img = NSImage(contentsOf: url) else { return nil }
        cache[k] = img
        return img
    }
}

struct AgentLogo: View {
    let kind: AgentKind; var size: CGFloat = 18
    var body: some View {
        if let img = AgentImages.image(kind) {
            if kind.tintsLogo {
                Image(nsImage: img).renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(kind.color).frame(width: size, height: size)
            } else {
                Image(nsImage: img).resizable().scaledToFit().frame(width: size, height: size)
            }
        } else {
            Circle().fill(kind.color).frame(width: size * 0.6, height: size * 0.6)
        }
    }
}
