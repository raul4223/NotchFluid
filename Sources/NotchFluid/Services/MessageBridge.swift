import AppKit
import ApplicationServices

/// Mensagens que chegam (Mensagens, WhatsApp e afins): lê o aviso que o próprio macOS mostra no canto da tela,
/// pela Acessibilidade. Não abre conversas, não lê o histórico e não guarda nada: o texto vive só enquanto o
/// aviso está no notch.
///
/// Responder: usa a ação "Responder" do próprio aviso do macOS. Se ele já sumiu, o Mensagens é acionado por
/// AppleScript (só quando o nome aponta para um único contato); nos outros apps o texto vai para a área de
/// transferência e o app é aberto. Nunca envia sem a pessoa apertar enviar.
final class MessageBridge {
    static let shared = MessageBridge()

    static let apps: [String: String] = [
        "com.apple.MobileSMS": "Mensagens", "net.whatsapp.WhatsApp": "WhatsApp", "ru.keepcoder.Telegram": "Telegram",
        "com.tdesktop.Telegram": "Telegram", "org.whispersystems.signal-desktop": "Signal",
        "com.tinyspeck.slackmacgap": "Slack", "com.hnc.Discord": "Discord",
    ]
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
            DispatchQueue.main.async { AlertCenter.shared.show(.message(m)) }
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
        return apps.first { d.hasPrefix($0.value.lowercased() + ",") }?.key ?? (d.hasPrefix("messages,") ? "com.apple.MobileSMS" : nil)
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

    func reply(to m: IncomingMessage, text: String, done: @escaping (ReplyResult) -> Void) {
        queue.async {
            var r = ReplyResult.copied
            if let b = self.banners[m.id], self.replyInBanner(b, text) { r = .sent }
            else if m.bundleID == "com.apple.MobileSMS", self.replyByScript(m.sender, text) { r = .sent }
            self.banners[m.id] = nil
            DispatchQueue.main.async {
                if r == .copied {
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

    /// Aciona "Responder" no aviso do macOS, escreve no campo que aparece e aperta enviar.
    private func replyInBanner(_ b: AXUIElement, _ text: String) -> Bool {
        var names: CFArray?
        guard AXUIElementCopyActionNames(b, &names) == .success, let list = names as? [String],
              let act = list.first(where: { let l = $0.lowercased(); return l.contains("responder") || l.contains("reply") }) else { return false }
        guard AXUIElementPerformAction(b, act as CFString) == .success else { return false }
        for _ in 0..<12 {
            usleep(120_000)
            let app = AXUIElementCreateApplication(pidOf(b))
            var field: AXUIElement?
            for w in children(app, kAXWindowsAttribute) { field = field ?? find(w, 0) { self.string($0, kAXRoleAttribute).map { $0 == kAXTextFieldRole || $0 == kAXTextAreaRole } ?? false } }
            guard let field else { continue }
            guard AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString) == .success else { return false }
            usleep(120_000)
            // confere que o texto entrou antes de enviar
            guard string(field, kAXValueAttribute) == text else { return false }
            for w in children(app, kAXWindowsAttribute) {
                if let send = find(w, 0, { e in
                    guard self.string(e, kAXRoleAttribute) == kAXButtonRole else { return false }
                    let t = ((self.string(e, kAXTitleAttribute) ?? "") + (self.string(e, kAXDescriptionAttribute) ?? "")).lowercased()
                    return t.contains("enviar") || t.contains("send")
                }) { return AXUIElementPerformAction(send, kAXPressAction as CFString) == .success }
            }
            return AXUIElementPerformAction(field, kAXConfirmAction as CFString) == .success
        }
        return false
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
                "stack=" + (string(e, "AXStackingIdentifier") ?? "-"), "desc=\(desc.count) app=\(known) marca=\(mark)", "valor=\((string(e, kAXValueAttribute) ?? "").count)"].joined(separator: " ") + "\n"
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

    // MARK: utilidades AX

    private func pidOf(_ e: AXUIElement) -> pid_t { var p: pid_t = 0; AXUIElementGetPid(e, &p); return p }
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
