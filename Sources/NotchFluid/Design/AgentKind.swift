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
    var isDetected: Bool {
        self == .antigravity ? !AntigravityRoot.all().isEmpty : FileManager.default.fileExists(atPath: dataPath)
    }
}

/// O Antigravity grava as conversas numa pasta por origem: app, IDE, `agy` do terminal e apps que o embutem (T3 Code).
struct AntigravityRoot {
    let path: String
    let app: String?          // app em que a conversa vive (nil: terminal ou desconhecido)
    let cli: Bool             // quem trabalha é o processo `agy`

    static func all() -> [AntigravityRoot] {
        let fm = FileManager.default, h = NSHomeDirectory(), g = h + "/.gemini/"
        var out = [AntigravityRoot(path: g + "antigravity", app: "com.google.antigravity", cli: false),
                   AntigravityRoot(path: g + "antigravity-ide", app: "com.google.antigravity-ide", cli: false),
                   AntigravityRoot(path: g + "antigravity-cli", app: nil, cli: true),
                   AntigravityRoot(path: g + "antigravity-acp", app: nil, cli: true)]
        let t3 = h + "/.t3/userdata/providers/antigravity"
        for account in (try? fm.contentsOfDirectory(atPath: t3)) ?? [] {
            out.append(AntigravityRoot(path: t3 + "/" + account + "/antigravity-acp", app: "com.t3tools.t3code", cli: true))
        }
        return out.filter { fm.fileExists(atPath: $0.path) }
    }
    /// Pasta de origem de uma conversa.
    static func of(_ conversation: String) -> AntigravityRoot? {
        all().first { FileManager.default.fileExists(atPath: $0.path + "/brain/" + conversation) }
    }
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
