import AppKit
import ApplicationServices

/// Mensagens que chegam (Mensagens, WhatsApp e afins): lê o aviso que o próprio macOS mostra no canto da tela,
/// pela Acessibilidade. Não abre conversas, não lê o histórico e não guarda nada: o texto vive só enquanto o
/// aviso está no notch.
///
/// Responder: usa a ação "Responder" do próprio aviso do macOS (quem envia é o app de mensagens, como se a pessoa
/// tivesse digitado ali; nada de API ou automação do WhatsApp). Se o aviso já sumiu, o Mensagens é acionado por
/// AppleScript (só quando o nome aponta para um único contato); nos outros apps o texto vai para a área de
/// transferência e o app é aberto. Nunca envia sem a pessoa apertar enviar.
final class MessageBridge {
    static let shared = MessageBridge()

    static let apps: [String: String] = (CommandLine.arguments.contains("--teste-responder") ? ["com.raul.avisoteste": "AvisoTeste"] : [:]).merging([
        "com.apple.MobileSMS": "Mensagens", "net.whatsapp.WhatsApp": "WhatsApp", "ru.keepcoder.Telegram": "Telegram",
        "com.tdesktop.Telegram": "Telegram", "org.whispersystems.signal-desktop": "Signal",
        "com.tinyspeck.slackmacgap": "Slack", "com.hnc.Discord": "Discord",
    ]) { a, _ in a }
    /// Nome para mostrar: o Mensagens se chama Messages em inglês.
    static func name(_ bundle: String) -> String { bundle == "com.apple.MobileSMS" ? L("Mensagens") : apps[bundle] ?? "app" }
    /// Como o Mensagens aparece nos avisos, no idioma do sistema.
    private static let messagesNames: Set<String> = {
        var n: Set = ["mensagens", "messages"]
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.MobileSMS") { n.insert(FileManager.default.displayName(atPath: u.path).lowercased()) }
        return n
    }()
    private static let ncID = "com.apple.notificationcenterui"

    private let queue = DispatchQueue(label: "nf.messages", qos: .userInitiated)
    private var observer: AXObserver?
    private var pid: pid_t = 0
    private var banners: [UUID: AXUIElement] = [:]          // só na fila
    private var recent: [(key: String, at: Date)] = []      // só na fila
    private var retry: Timer?

    func update() {
        let want = Prefs.shared.alertMessages && Accessibility.granted
        if want { attach() } else { detach() }
    }

    private func attach() {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.ncID).first else { return }
        if retry == nil {
            // a Central de Notificações pode reiniciar: confere de vez em quando
            let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.update() }
            t.tolerance = 15; RunLoop.main.add(t, forMode: .common); retry = t
        }
        guard app.processIdentifier != pid else { return }
        dropObserver()
        var ob: AXObserver?
        let cb: AXObserverCallback = { _, _, _, _ in MessageBridge.shared.scanSoon() }
        guard AXObserverCreate(app.processIdentifier, cb, &ob) == .success, let ob else { return }
        let el = AXUIElementCreateApplication(app.processIdentifier)
        for n in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification] {
            AXObserverAddNotification(ob, el, n as CFString, nil)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(ob), .commonModes)
        observer = ob; pid = app.processIdentifier
    }
    private func dropObserver() {
        if let o = observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes) }
        observer = nil; pid = 0
    }
    private func detach() {
        dropObserver(); retry?.invalidate(); retry = nil
        queue.async { self.banners = [:]; self.recent = [] }
    }

    private var scanQueued = false
    private func scanSoon() {
        guard !scanQueued else { return }
        scanQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            self.scanQueued = false
            let p = self.pid
            guard p != 0 else { return }
            self.queue.async { self.scan(p) }
        }
    }

    // MARK: leitura (fila)

    private func scan(_ pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        var found: [AXUIElement] = []
        for w in children(app, kAXWindowsAttribute) { collect(w, into: &found, depth: 0) }
        if let f = Self.trace { trace(app, found.count, f) }
        for b in found {
            guard let (bundle, sender, text) = read(b) else { continue }
            let key = "\(bundle)|\(sender)|\(text)"
            let now = Date()
            recent.removeAll { now.timeIntervalSince($0.at) > 12 }
            if recent.contains(where: { $0.key == key }) { continue }
            recent.append((key, now))
            let m = IncomingMessage(bundleID: bundle, sender: sender, text: text)
            if banners.count > 8 { banners = [:] }
            banners[m.id] = b
            DispatchQueue.main.async { AlertCenter.shared.show(.message(m)); if Self.test != nil { self.runTest(m) } }
        }
    }

    private func collect(_ e: AXUIElement, into out: inout [AXUIElement], depth: Int) {
        guard depth < 9 else { return }
        if let s = string(e, kAXSubroleAttribute), s.hasPrefix("AXNotificationCenter"), s != "AXNotificationCenterStack" || string(e, "AXStackingIdentifier") != nil {
            out.append(e); return
        }
        for c in children(e, kAXChildrenAttribute) { collect(c, into: &out, depth: depth + 1) }
    }

    /// (bundle, quem mandou, texto) de um aviso; nil se não for de um app de mensagens.
    private func read(_ b: AXUIElement) -> (String, String, String)? {
        let desc = string(b, kAXDescriptionAttribute) ?? ""
        let stacking = string(b, "AXStackingIdentifier") ?? ""
        guard let bundle = Self.app(desc: desc, stacking: stacking) else { return nil }
        var title = "", subtitle = "", body = "", loose: [String] = []
        texts(b, depth: 0) { id, v in
            switch id {
            case "title": title = v
            case "subtitle": subtitle = v
            case "body": body = v
            default: loose.append(v)
            }
        }
        if title.isEmpty, let f = loose.first { title = f; if body.isEmpty, loose.count > 1 { body = loose[1] } }
        guard !title.isEmpty else { return nil }
        if !subtitle.isEmpty { title += " · " + subtitle }
        return (bundle, title, body)
    }

    /// De que app é o aviso. O macOS 27 não informa mais o identificador, então vale o nome no começo da descrição ("WhatsApp, Ana, Oi").
    static func app(desc: String, stacking: String) -> String? {
        if let b = apps.keys.first(where: { stacking.contains($0) }) { return b }
        let d = clean(desc).lowercased()
        return apps.first { d.hasPrefix($0.value.lowercased() + ",") }?.key ?? (messagesNames.contains { d.hasPrefix($0 + ",") } ? "com.apple.MobileSMS" : nil)
    }

    private func texts(_ e: AXUIElement, depth: Int, _ f: (String, String) -> Void) {
        guard depth < 6 else { return }
        if string(e, kAXRoleAttribute) == kAXStaticTextRole, let v = string(e, kAXValueAttribute), !v.isEmpty {
            f(string(e, kAXIdentifierAttribute) ?? "", v)
        }
        for c in children(e, kAXChildrenAttribute) { texts(c, depth: depth + 1, f) }
    }

    // MARK: responder

    enum ReplyResult { case sent, copied }

    /// O aviso do macOS some em uns 5 s. Assim que a pessoa mostra que vai responder, abre o campo "Responder" oficial
    /// dele, que mantém o aviso na tela enquanto ela escreve no notch. `ok` falso: não dá para responder por aqui.
    /// `typed` é o que ela já digitou e caiu no campo do macOS antes de o notch retomar o teclado.
    func hold(_ m: IncomingMessage, done: @escaping (_ ok: Bool, _ typed: @escaping (@escaping (String) -> Void) -> Void) -> Void) {
        queue.async {
            let f = self.openField(m)
            if f != nil { self.held.insert(m.id) }
            DispatchQueue.main.async {
                done(f != nil || m.bundleID == "com.apple.MobileSMS") { give in
                    guard let f else { return }
                    self.queue.asyncAfter(deadline: .now() + 0.12) {
                        guard self.held.contains(m.id), let t = self.string(f, kAXValueAttribute), !t.isEmpty else { return }
                        AXUIElementSetAttributeValue(f, kAXValueAttribute as CFString, "" as CFString)
                        DispatchQueue.main.async { give(t) }
                    }
                }
            }
        }
    }
    /// Mouse parado no aviso do notch: mostra os detalhes do aviso do macOS, que assim não some sozinho.
    func pin(_ m: IncomingMessage) {
        queue.async {
            guard !self.held.contains(m.id), let b = self.live(m), let a = self.actions(b).first(where: { Self.has($0, Self.detailWords) }) else { return }
            AXUIElementPerformAction(b, a as CFString); self.held.insert(m.id)
        }
    }
    /// Desistiu de responder: recolhe o aviso que `hold` ou `pin` seguraram; ele some sozinho e fica no histórico do macOS.
    func release(_ m: IncomingMessage) {
        queue.async {
            guard self.held.remove(m.id) != nil, let b = self.live(m) else { return }
            let all = self.actions(b)
            if let a = all.first(where: { Self.has($0, Self.hideWords) }) ?? all.first(where: { Self.has($0, Self.closeWords) }) { AXUIElementPerformAction(b, a as CFString) }
        }
    }

    func reply(to m: IncomingMessage, text: String, done: @escaping (ReplyResult) -> Void) {
        queue.async {
            var r = ReplyResult.copied
            if self.replyInBanner(m, text) { r = .sent }
            else if m.bundleID == "com.apple.MobileSMS", self.replyByScript(m.sender, text) { r = .sent }
            else if let b = self.live(m) { AXUIElementPerformAction(b, kAXPressAction as CFString) }      // clicar no aviso abre a conversa certa
            self.banners[m.id] = nil; self.held.remove(m.id)
            DispatchQueue.main.async {
                if r == .copied, Self.test == nil {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    self.openApp(m.bundleID)
                }
                done(r)
            }
        }
    }

    func openApp(_ bundle: String) {
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return }
        NSWorkspace.shared.openApplication(at: u, configuration: .init())
    }

    private var held: Set<UUID> = []          // só na fila: avisos que este app abriu e precisa soltar
    private static let replyWords = ["responder", "reply", "répondre", "antworten", "rispondi"]
    private static let sendWords = ["enviar", "send", "envoyer", "senden", "invia"]
    private static let detailWords = ["mostrar detalhes", "show details", "afficher les détails", "details einblenden", "mostrar detalles", "mostra dettagli"]
    private static let hideWords = ["ocultar detalhes", "hide details", "masquer les détails", "details ausblenden", "ocultar detalles", "nascondi dettagli"]
    private static let closeWords = ["fechar", "close", "limpar", "clear", "fermer", "schließen", "cerrar", "chiudi"]
    private static func has(_ s: String, _ words: [String]) -> Bool { let l = s.lowercased(); return words.contains { l.contains($0) } }

    /// O aviso desta mensagem que está na tela agora. O macOS pode recriar o elemento, então vale o que está escrito nele.
    private func live(_ m: IncomingMessage) -> AXUIElement? {
        func same(_ b: AXUIElement) -> Bool { read(b).map { $0.0 == m.bundleID && $0.1 == m.sender && $0.2 == m.text } ?? false }
        if let b = banners[m.id], same(b) { return b }
        guard pid != 0 else { return nil }
        let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 1)
        var found: [AXUIElement] = []
        for w in children(app, kAXWindowsAttribute) { collect(w, into: &found, depth: 0) }
        return found.first(where: same)
    }
    private func field(in b: AXUIElement) -> AXUIElement? {
        find(b, 0) { let r = self.string($0, kAXRoleAttribute); return r == kAXTextFieldRole || r == kAXTextAreaRole }
    }
    /// Campo de resposta do aviso, acionando "Responder" se ainda não estiver aberto.
    private func openField(_ m: IncomingMessage) -> AXUIElement? {
        guard let b = live(m) else { return nil }
        if let f = field(in: b) { return f }
        guard let act = actions(b).first(where: { Self.has($0, Self.replyWords) }) else { return nil }
        AXUIElementPerformAction(b, act as CFString)          // às vezes devolve erro mesmo tendo aberto: vale o campo aparecer
        for _ in 0..<25 {
            usleep(100_000)
            if let n = live(m), let f = field(in: n) { return f }
        }
        return nil
    }

    /// Escreve no campo do aviso, confere e aperta enviar. Só no aviso desta mensagem: nunca em outro.
    private func replyInBanner(_ m: IncomingMessage, _ text: String) -> Bool {
        guard let f = openField(m) else { return false }
        guard AXUIElementSetAttributeValue(f, kAXValueAttribute as CFString, text as CFString) == .success else { return false }
        usleep(150_000)
        guard string(f, kAXValueAttribute) == text, let b = live(m) else { return false }
        if let send = find(b, 0, { self.string($0, kAXRoleAttribute) == kAXButtonRole && Self.has((self.string($0, kAXTitleAttribute) ?? "") + (self.string($0, kAXDescriptionAttribute) ?? ""), Self.sendWords) }) {
            return AXUIElementPerformAction(send, kAXPressAction as CFString) == .success
        }
        return AXUIElementPerformAction(f, kAXConfirmAction as CFString) == .success
    }

    /// iMessage pelo próprio app Mensagens. Nome e texto vão como argumentos (nunca dentro do script),
    /// e só envia se o nome corresponder a exatamente um contato.
    private func replyByScript(_ sender: String, _ text: String) -> Bool {
        let script = """
        on run argv
          tell application "Messages"
            set found to every participant whose full name is (item 1 of argv)
            set hs to {}
            repeat with p in found
              if (handle of p) is not in hs then set end of hs to (handle of p)
            end repeat
            if (count of hs) is not 1 then error "ambiguo"
            send (item 2 of argv) to (item 1 of found)
          end tell
        end run
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script, sender, text]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    // MARK: diagnóstico

    /// `--trace-avisos arquivo`: grava só a ESTRUTURA dos avisos do macOS (papéis, identificadores e tamanhos), nunca o que está escrito.
    private static let trace = CommandLine.arguments.firstIndex(of: "--trace-avisos").map { CommandLine.arguments[$0 + 1] }
    private func trace(_ app: AXUIElement, _ found: Int, _ file: String) {
        var out = "== avisos reconhecidos: \(found)\n"
        func walk(_ e: AXUIElement, _ d: Int) {
            guard d < 14 else { return }
            let desc = string(e, kAXDescriptionAttribute) ?? ""
            // do texto, só se ele começa com o nome de um app conhecido e com que caractere invisível
            let clean = Self.clean(desc), known = Self.apps.values.first { clean.lowercased().hasPrefix($0.lowercased()) } ?? "-"
            let mark = desc.unicodeScalars.first.map { $0.properties.isDefaultIgnorableCodePoint ? "U+" + String($0.value, radix: 16) : "-" } ?? "-"
            out += String(repeating: "  ", count: d) + [string(e, kAXRoleAttribute) ?? "?", string(e, kAXSubroleAttribute) ?? "-", "id=" + (string(e, kAXIdentifierAttribute) ?? "-"),
                "stack=" + (string(e, "AXStackingIdentifier") ?? "-"), "desc=\(desc.count) app=\(known) marca=\(mark)", "valor=\((string(e, kAXValueAttribute) ?? "").count)", "ações=" + actions(e).map { $0.components(separatedBy: "\n")[0] }.joined(separator: "/")].joined(separator: " ") + "\n"
            for c in children(e, kAXChildrenAttribute) { walk(c, d + 1) }
        }
        for w in children(app, kAXWindowsAttribute) { walk(w, 1) }
        guard let h = FileHandle(forWritingAtPath: file) ?? { FileManager.default.createFile(atPath: file, contents: nil); return FileHandle(forWritingAtPath: file) }() else { return }
        h.seekToEndOfFile(); h.write(Data(out.utf8)); try? h.close()
    }
    /// Alguns apps põem marcas invisíveis no próprio nome (o do WhatsApp começa com U+200E).
    static func clean(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint })).trimmingCharacters(in: .whitespaces)
    }

    static let testTap = Notification.Name("nf.teste.toque")
    /// `--teste-responder p1,h2,s8` com o AvisoTeste: 1 s depois de chegar o aviso para o mouse, aos 2 s clica em responder, aos 8 s envia ("r8" desiste).
    private static let test = CommandLine.arguments.firstIndex(of: "--teste-responder").map { CommandLine.arguments[$0 + 1].split(separator: ",") }
    private func runTest(_ m: IncomingMessage) {
        guard m.bundleID == "com.raul.avisoteste", let f = Self.trace else { return }
        let t0 = Date()
        func note(_ s: String) {
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-", key = NSApp.keyWindow != nil
            queue.async {
                let a = AXUIElementCreateApplication(self.pid); self.trace(a, 0, f)
                let b = self.live(m), line = String(format: "## %.1f ", -t0.timeIntervalSinceNow) + "\(m.text) \(s) | naTela=\(b != nil) campo=\(b.flatMap { self.field(in: $0) } != nil) tecladoNoNotch=\(key) frente=\(front)\n"
                if let h = FileHandle(forWritingAtPath: f) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
            }
        }
        for step in Self.test ?? [] {
            DispatchQueue.main.asyncAfter(deadline: .now() + (Double(step.dropFirst()) ?? 0)) {
                switch step.first {
                case "u": NotificationCenter.default.post(name: Self.testTap, object: nil); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { note("clicou em Responder") }
                case "e": NotificationCenter.default.post(name: Self.testTap, object: "Pela interface: ação"); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { note("clicou em Enviar") }
                case "p": self.pin(m); note("parou o mouse")
                case "h":
                    AlertCenter.shared.replying = true
                    self.hold(m) { ok, typed in
                        NSApp.windows.first { $0 is NotchPanel }?.makeKey(); typed { note("digitado antes: \($0.count) letras") }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { note("segurou=\(ok)") }
                    }
                case "s": note("antes de enviar"); self.reply(to: m, text: "Olá, “teste” 👋 \(m.text)") { note("resultado=\($0)"); AlertCenter.shared.dismiss() }
                case "r": self.release(m); AlertCenter.shared.dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { note("desistiu") }
                default: note("agora")
                }
            }
        }
    }

    // MARK: utilidades AX

    private func actions(_ e: AXUIElement) -> [String] {
        var n: CFArray?
        return AXUIElementCopyActionNames(e, &n) == .success ? n as? [String] ?? [] : []
    }

    private func find(_ e: AXUIElement, _ depth: Int, _ ok: (AXUIElement) -> Bool) -> AXUIElement? {
        guard depth < 10 else { return nil }
        if ok(e) { return e }
        for c in children(e, kAXChildrenAttribute) { if let f = find(c, depth + 1, ok) { return f } }
        return nil
    }
    private func string(_ e: AXUIElement, _ a: String) -> String? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v as? String : nil
    }
    private func children(_ e: AXUIElement, _ a: String) -> [AXUIElement] {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? (v as? [AXUIElement]) ?? [] : []
    }
}
