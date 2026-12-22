import SwiftUI
import AppKit

/// Mensagem recebida (Mensagens, WhatsApp…), lida do aviso do próprio macOS.
struct IncomingMessage: Equatable {
    var id = UUID()
    var bundleID: String
    var sender: String
    var text: String
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// Avisos rápidos que crescem do notch fechado e somem sozinhos.
enum NotchAlert: Equatable {
    enum Level: Equatable { case volume, brightness }
    case level(Level, value: Double, muted: Bool)
    case battery(name: String, icon: String, percent: Int, detail: String, low: Bool, product: Int? = nil)
    case download(url: URL, size: Int64)
    case message(IncomingMessage)
    case ask(AgentAsk)
    case info(icon: String, colorHex: String, title: String, detail: String)

    /// Tem algo para clicar: passar o mouse segura o aviso em vez de abrir o notch.
    var interactive: Bool {
        switch self { case .download, .message, .ask: true; default: false }
    }
    var isLevel: Bool { if case .level = self { return true }; return false }
    var duration: TimeInterval {
        switch self {
        case .level: 1.4
        case .message: 7
        case .ask: .infinity                 // só sai com a resposta (ou quando o agente retoma a pergunta)
        case .download: 5
        default: 4
        }
    }
    /// Tamanho da bolha: a faixa do notch fica vazia e o aviso mora logo abaixo dela.
    func size(notch: CGSize, replying: Bool) -> CGSize {
        switch self {
        case .level: CGSize(width: max(notch.width + 90, 300), height: notch.height + 36)
        case .message: CGSize(width: 430, height: notch.height + (replying ? 112 : 66))
        case .ask(let a):
            switch a.body {
            case .permission: CGSize(width: 480, height: notch.height + 172)
            case .questions(let q):
                // a maior das perguntas define o tamanho, para a bolha não pular entre elas
                CGSize(width: 520, height: notch.height + 104 + (q.map { CGFloat(($0.options.count + 1) / 2) * 47 + ($0.text.count > 128 ? 50 : $0.text.count > 62 ? 34 : 17) }.max() ?? 0))
            }
        default: CGSize(width: 390, height: notch.height + 64)
        }
    }
    var radii: (CGFloat, CGFloat) { if case .ask = self { return (30, 46) }; return isLevel ? (14, 32) : (20, 42) }
}

/// Fila de avisos. Níveis (volume/brilho) passam na frente na hora; os outros esperam a vez.
final class AlertCenter: ObservableObject {
    static let shared = AlertCenter()
    @Published private(set) var current: NotchAlert?
    /// Respondendo a uma mensagem: a bolha cresce e o aviso não some.
    @Published var replying = false { didSet { if !replying { schedule() } } }
    /// Mouse em cima: segura o aviso.
    var hovering = false { didSet { if hovering != oldValue { schedule(); if hovering { pinSoon() } } } }
    /// Lendo a mensagem com o mouse em cima: segura também o aviso do macOS, que é por onde a resposta sai.
    private func pinSoon() {
        guard case .message(let m)? = current else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.hovering, !self.replying, case .message(let n)? = self.current, n == m else { return }
            MessageBridge.shared.pin(m)
        }
    }

    private var waiting: [NotchAlert] = []
    private var work: DispatchWorkItem?

    func show(_ a: NotchAlert) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard Settings.onboardingDone else { return }
        switch a {
        case .download(let u, _):
            NotificationLog.shared.add(icon: "arrow.down.circle.fill", color: "5AA6FF", title: L("Download concluído"), subtitle: u.lastPathComponent)
        case .battery(let n, let i, let p, _, true, _):
            NotificationLog.shared.add(icon: i, color: "FF5245", title: L("Bateria fraca"), subtitle: L("\(n) com \(p)%"))
        default: break
        }
        if a.isLevel {
            if let c = current, !c.isLevel {
                // não perde o que estava na tela: volta depois do nível (mensagem em resposta nunca é interrompida)
                if replying { return }
                waiting.insert(c, at: 0)
            }
            present(a)
        } else if case .ask = a, let c = current, !replying {      // o agente está parado esperando: passa na frente
            if !c.isLevel { waiting.insert(c, at: 0) }
            present(a)
        } else if current == nil {
            present(a)
        } else if case .message = a, case .message? = current, !replying, !hovering {
            present(a)          // a mais nova entra na hora: o aviso do macOS por onde se responde só dura uns 5 s
        } else {
            waiting.append(a)
            if waiting.count > 6 { waiting.removeFirst() }
        }
    }

    func dismiss() {
        if case .message(let m)? = current { MessageBridge.shared.release(m) }
        work?.cancel(); work = nil
        if replying { replying = false }
        work?.cancel(); work = nil
        hovering = false
        if waiting.isEmpty { withAnimation(Anim.peek) { current = nil } } else { present(waiting.removeFirst()) }
    }

    /// Pergunta respondida ou devolvida ao agente.
    func withdraw(_ id: UUID) {
        waiting.removeAll { if case .ask(let a) = $0 { return a.id == id }; return false }
        if case .ask(let a)? = current, a.id == id { dismiss() }
    }

    private func present(_ a: NotchAlert) {
        withAnimation(current?.isLevel == true && a.isLevel ? nil : Anim.peek) { current = a }
        schedule()
    }

    private func schedule() {
        work?.cancel(); work = nil
        guard let c = current, c.duration < .infinity, !replying, !(hovering && c.interactive) else { return }
        let w = DispatchWorkItem { [weak self] in self?.dismiss() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (hovering ? 2 : c.duration), execute: w)
    }
}
