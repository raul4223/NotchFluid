import AppKit
import SwiftUI

/// Cenas para capturas e testes: `--alert volume`, `--fullscreen`, `--gallery`, `--lock-preview`, `--demo-data`.
enum DebugScenes {
    static func run(_ a: [String]) {
        if a.contains("--compose") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { AgentBridge.shared.draft = "Ficou ótimo! Agora publica no site."; AgentBridge.shared.composing = "fake:claude" }
        }
        func after(_ d: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + d, execute: f) }
        func value(_ k: String) -> String? { a.firstIndex(of: k).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
        if a.contains("--fullscreen") { after(2.5) { FullscreenPlayer.shared.show() } }
        if a.contains("--gallery") { after(1) { GalleryWindow.shared.show() } }
        if a.contains("--lock-preview") { after(1.5) { LockScreen.shared.show(locked: false) } }
        if let s = value("--settings") { after(1) { SettingsWindow.shared.show(SettingsSection(rawValue: s)) } }
        if a.contains("--fake-timer") { after(0.5) { TimerModel.shared.add(1490); TimerModel.shared.start(); AwakeModel.shared.start(minutes: 42) } }
        if let k = value("--alert") {
            after(1.5) {
                let c = AlertCenter.shared
                switch k {
                case "volume": c.show(.level(.volume, value: 0.62, muted: false))
                case "ask":
                    c.show(.ask(AgentAsk(id: UUID(), kind: .claude, project: "meu-site", body: .questions([
                        .init(text: "Como você quer a página inicial?", header: "Estilo", options: [
                            .init(label: L("Minimalista"), detail: L("Poucos elementos, muito espaço")), .init(label: "Colorida", detail: L("Fotos grandes e cores fortes")),
                            .init(label: "Editorial", detail: "Texto em destaque, como revista")], multi: false),
                        .init(text: "Quais seções entram?", header: "Seções", options: [.init(label: "Preços", detail: ""), .init(label: "Contato", detail: "")], multi: true)]))))
                case "permission":
                    c.show(.ask(AgentAsk(id: UUID(), kind: .codex, project: "loja", body: .permission(tool: "shell", detail: "npm run build && npm test"))))
                case "brightness": c.show(.level(.brightness, value: 0.4, muted: false))
                case "battery": c.show(.battery(name: "AirPods Pro", icon: "airpods.pro", percent: 100, detail: L("Carga completa"), low: false, product: 0x2024))
                case "mac": c.show(.battery(name: "MacBook", icon: "bolt.fill", percent: 80, detail: L("Na tomada"), low: false, product: DeviceArt.mac))
                case "low": c.show(.battery(name: "Magic Keyboard", icon: "keyboard.fill", percent: 9, detail: L("Bateria fraca"), low: true, product: 0x029C))
                case "download": if let f = value("--file") { c.show(.download(url: URL(fileURLWithPath: f), size: DownloadWatcher.size(of: URL(fileURLWithPath: f)))) }
                default:
                    c.show(.message(IncomingMessage(bundleID: "com.apple.MobileSMS", sender: L("Ana"), text: L("Vamos almoçar amanhã?"))))
                    if k == "reply" { after(0.8) { c.replying = true } }
                }
            }
        }
    }
}
