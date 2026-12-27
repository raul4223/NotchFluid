import Foundation
import AppKit
import JavaScriptCore
import SwiftUI

/// Pergunta (ou pedido de permissão) que um agente está fazendo agora, à espera da resposta no notch.
struct AgentAsk: Equatable, Identifiable {
    struct Option: Equatable { let label: String; let detail: String }
    struct Question: Equatable { let text: String; let header: String; let options: [Option]; let multi: Bool }
    enum Body: Equatable { case questions([Question]); case permission(tool: String, detail: String) }
    let id: UUID
    let kind: AgentKind
    let project: String
    let body: Body
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// Responder aos agentes pelo notch.
/// Claude Code e Codex chamam um script nosso (hook oficial deles), que conversa com o app por um socket local
/// (só deste usuário; nada passa pela rede). Sem o app aberto o script sai na hora e o agente segue como sempre.
final class AgentBridge: ObservableObject {
    static let shared = AgentBridge()

    /// Sessão em que a pessoa está escrevendo e o rascunho (sobrevive à troca "rodando" → "terminou").
    @Published var composing: String?
    @Published var draft = ""
    /// Respostas guardadas para quando o agente terminar o que está fazendo.
    @Published private(set) var queued: [String: String] = [:]
    /// Sessões do Claude terminadas que ainda escutam uma resposta.
    @Published private(set) var listening: Set<String> = []
    @Published private(set) var lastError: String?

    private final class Conn {
        let fd: Int32; let session: String; let host: NSRunningApplication?; let input: [String: Any]
        var ask: AgentAsk?
        let born = Date()
        init(fd: Int32, session: String, host: NSRunningApplication?, input: [String: Any]) { self.fd = fd; self.session = session; self.host = host; self.input = input }
    }
    private var asks: [UUID: Conn] = [:]            // main
    private var stops: [String: Conn] = [:]         // main: sessão → hook de fim esperando
    private var hosts: [String: NSRunningApplication] = [:]
    private var server: DispatchSourceRead?
    private var sweep: Timer?
    private let queue = DispatchQueue(label: "nf.agentbridge", qos: .userInitiated, attributes: .concurrent)

    private static let home = ProcessInfo.processInfo.environment["NF_AGENT_HOME"] ?? NSHomeDirectory()
    private static let dir = home + "/Library/Application Support/NotchFluid"
    private static let sock = dir + "/agent.sock", script = dir + "/agent-hook.sh"
    private static let mark = "NotchFluid/agent-hook.sh"
    /// Teste automático: responde sozinho após 5 s. Só vale com a pasta de usuário de mentira.
    private static let testing: Bool = { let e = ProcessInfo.processInfo.environment; return e["NF_AGENT_HOME"] != nil && e["NF_AGENT_TEST"] != nil }()
    /// Tempo máximo segurando uma pergunta; depois ela aparece no app do agente.
    private static let askLimit: TimeInterval = 180

    // MARK: ligar / desligar

    private init() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            // voltou para o app do agente: devolve a pergunta para lá
            guard let self, !Prefs.shared.agentAskAlways, let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            for c in self.asks.values where c.host?.processIdentifier == a.processIdentifier { self.release(c) }
        }
    }

    /// Segue os Ajustes: liga o socket e mantém os hooks instalados, ou desfaz tudo.
    func update() {
        let on = Prefs.shared.agentReply || Prefs.shared.agentApprove
        if on {
            listen()
            if let e = install() { lastError = e } else if lastError != nil { lastError = nil }
        } else {
            uninstall()
            stopServer()
        }
    }

    private func install() -> String? {
        let fm = FileManager.default
        do {
            try fm.createDirectory(atPath: Self.dir, withIntermediateDirectories: true)
            let text = """
            #!/bin/sh
            # NotchFluid: leva perguntas do agente ao notch e traz a resposta. Tudo local (socket deste usuário).
            # Se o NotchFluid não estiver aberto, sai sem fazer nada. Desligue em Ajustes > Agentes.
            s="$(dirname "$0")/agent.sock"
            [ -S "$s" ] || exit 0
            # "claude -p" e scripts só terminam quando os hooks terminam: ali não esperamos resposta.
            if [ "$1:$CLAUDE_CODE_ENTRYPOINT" != "claude:cli" ] && [ "$1:$CLAUDE_CODE_ENTRYPOINT" != "claude:claude-desktop" ] && [ "$1:$CLAUDE_CODE_ENTRYPOINT" != "claude:claude-vscode" ]; then w=no; else w=yes; fi
            i=$(cat)
            case "$w:$i" in no:*'"hook_event_name":"Stop"'*) exit 0 ;; esac
            r=$({ printf '%s\\n' "$1"; printf '%s' "$i"; printf '\\n__NF_END__\\n'; } | /usr/bin/nc -U "$s" 2>/dev/null)
            case "$r" in
              "") exit 0 ;;
              2\\ *) printf '%s' "${r#2 }" >&2; exit 2 ;;
              *) printf '%s' "${r#0 }"; exit 0 ;;
            esac

            """
            if (try? String(contentsOfFile: Self.script, encoding: .utf8)) != text { try text.write(toFile: Self.script, atomically: true, encoding: .utf8) }
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.script)
        } catch { return L("Não deu para criar o arquivo de integração: \(error.localizedDescription)") }
        let reply = Prefs.shared.agentReply, approve = Prefs.shared.agentApprove
        var claude: [(String, String?, [String: Any])] = [], codex: [(String, String?, [String: Any])] = []
        if reply {
            claude.append(("PreToolUse", "AskUserQuestion", ["timeout": 300]))
            claude.append(("Stop", nil, ["asyncRewake": true, "timeout": 14400]))      // não segura o agente: espera em segundo plano
        }
        if approve {
            claude.append(("PermissionRequest", nil, ["timeout": 300]))
            codex.append(("PermissionRequest", nil, ["timeout": 300]))
        }
        if AgentKind.claude.isDetected || Self.home != NSHomeDirectory(), let e = edit(Self.home + "/.claude/settings.json", "claude", claude) { return e }
        if AgentKind.codex.isDetected, let e = edit(Self.home + "/.codex/hooks.json", "codex", codex) { return e }
        return nil
    }
    private func uninstall() {
        for (f, a) in [("/.claude/settings.json", "claude"), ("/.codex/hooks.json", "codex")] { lastError = edit(Self.home + f, a, []) ?? lastError }
    }

    /// Troca só as NOSSAS entradas do arquivo de hooks, preservando o resto e a ordem das chaves
    /// (por isso JavaScriptCore, não JSONSerialization). Guarda uma cópia antes da primeira mudança.
    private func edit(_ path: String, _ agent: String, _ entries: [(String, String?, [String: Any])]) -> String? {
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()          // dotfiles com link simbólico
        let fm = FileManager.default
        let exists = fm.fileExists(atPath: url.path)
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        if exists && old.isEmpty && ((try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0) != 0 { return L("Não deu para ler \(path).") }
        if entries.isEmpty && !old.contains(Self.mark) { return nil }
        let new: [[String: Any]] = entries.map { ev, matcher, extra in
            var h: [String: Any] = ["type": "command", "command": "/bin/sh \"\(Self.script)\" \(agent)"]
            extra.forEach { h[$0] = $1 }
            var g: [String: Any] = ["hooks": [h]]
            if let matcher { g["matcher"] = matcher }
            return ["event": ev, "group": g]
        }
        guard let js = JSContext(), let nd = try? JSONSerialization.data(withJSONObject: new, options: .sortedKeys), let ns = String(data: nd, encoding: .utf8) else { return L("Erro interno ao montar os hooks.") }
        js.setObject(old.isEmpty ? "{}" : old, forKeyedSubscript: "src" as NSString)
        js.setObject(ns, forKeyedSubscript: "add" as NSString)
        js.setObject(Self.mark, forKeyedSubscript: "mark" as NSString)
        let r = js.evaluateScript("""
        (function(){ var o; try { o = JSON.parse(src) } catch(e) { return null }
          if (typeof o !== 'object' || o === null || Array.isArray(o)) return null;
          var before = JSON.stringify(o), h = o.hooks || {};
          if (typeof h !== 'object' || Array.isArray(h)) return null;
          Object.keys(h).forEach(function(k){ if (!Array.isArray(h[k])) return;
            var had = h[k].length;
            h[k] = h[k].map(function(g){ if (!g || !Array.isArray(g.hooks)) return g;
              var keep = g.hooks.filter(function(x){ return !(x && typeof x.command === 'string' && x.command.indexOf(mark) >= 0) });
              if (keep.length === g.hooks.length) return g; if (!keep.length) return null; g.hooks = keep; return g }).filter(function(g){ return g !== null });
            if (had && !h[k].length) delete h[k] });
          JSON.parse(add).forEach(function(a){ (h[a.event] = h[a.event] || []).push(a.group) });
          if (Object.keys(h).length) o.hooks = h; else delete o.hooks;
          var after = JSON.stringify(o); return after === before ? '' : JSON.stringify(o, null, 2) + '\\n' })()
        """)
        guard let r, r.isString, let out = r.toString() else { return L("O arquivo \(path) não é um JSON válido, então não mexi nele.") }
        if out.isEmpty { return nil }
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let backup = url.path + ".antes-do-notchfluid"
            if exists && !fm.fileExists(atPath: backup) { try fm.copyItem(atPath: url.path, toPath: backup) }
            let perm = (try? fm.attributesOfItem(atPath: url.path)[.posixPermissions]) ?? 0o600
            try out.write(to: url, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: perm], ofItemAtPath: url.path)
        } catch { return L("Não deu para salvar \(path): \(error.localizedDescription)") }
        return nil
    }

    // MARK: socket

    /// Arquivo do socket que este app criou; muda se outra cópia do NotchFluid tomar o lugar.
    private var inode: UInt64 = 0
    private var guardian: Timer?
    private static func inode(_ path: String) -> UInt64 { var st = stat(); return stat(path, &st) == 0 ? UInt64(st.st_ino) : 0 }

    /// Tem alguém escutando nesse endereço?
    private static func alive(_ addr: sockaddr_un) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0); guard fd >= 0 else { return false }
        defer { close(fd) }
        var a = addr
        return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } } == 0
    }

    /// Duas cópias abertas (ou uma que fechou mal) não podem deixar as perguntas sem dono: confere a cada 15 s e retoma.
    private func watchSocket() {
        guard guardian == nil else { return }
        let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.server != nil {
                guard Self.inode(Self.sock) != self.inode else { return }
                self.server?.cancel(); self.server = nil         // o caminho já não leva a este app
            }
            self.listen()
        }
        t.tolerance = 5; RunLoop.main.add(t, forMode: .common); guardian = t
    }

    private func listen() {
        watchSocket()
        guard server == nil else { return }
        try? FileManager.default.createDirectory(atPath: Self.dir, withIntermediateDirectories: true)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(Self.sock.utf8CString)
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); lastError = L("Caminho da pasta do usuário longo demais."); return }
        withUnsafeMutableBytes(of: &addr.sun_path) { p in bytes.withUnsafeBytes { p.copyMemory(from: $0) } }
        guard !Self.alive(addr) else { close(fd); return }       // outra cópia já atende; watchSocket tenta de novo
        unlink(Self.sock)
        let mask = umask(0o177)
        let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        umask(mask)
        guard ok == 0, Darwin.listen(fd, 16) == 0 else { close(fd); lastError = L("Não deu para abrir a comunicação local com os agentes."); return }
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        s.setEventHandler { [weak self] in
            let c = accept(fd, nil, nil)
            guard c >= 0 else { return }
            self?.queue.async { self?.read(c) }
        }
        s.setCancelHandler { close(fd) }
        s.resume()
        server = s; inode = Self.inode(Self.sock)
    }
    func stopServer() {
        guardian?.invalidate(); guardian = nil
        guard server != nil else { return }
        server?.cancel(); server = nil
        if Self.inode(Self.sock) == inode { unlink(Self.sock) }
        Array(asks.values).forEach(release)
        stops.values.forEach { close($0.fd) }; stops = [:]; listening = []
        queued = [:]
    }

    private func read(_ fd: Int32) {
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var data = Data(), buf = [UInt8](repeating: 0, count: 65536)
        let end = Data("\n__NF_END__\n".utf8)
        while data.count < 8_000_000 {
            let n = Darwin.read(fd, &buf, buf.count)
            if n <= 0 { break }
            data.append(contentsOf: buf[0..<n])
            if data.suffix(end.count) == end { break }
        }
        guard data.suffix(end.count) == end, let nl = data.firstIndex(of: 0x0A),
              let kind = AgentKind(rawValue: String(decoding: data[..<nl], as: UTF8.self)),
              let o = (try? JSONSerialization.jsonObject(with: data[(nl + 1)..<(data.endIndex - end.count)])) as? [String: Any],
              let ev = o["hook_event_name"] as? String, let sid = o["session_id"] as? String else { close(fd); return }
        let host = Self.testing ? nil : Self.hostApp(fd)
        DispatchQueue.main.async { self.handle(ev, kind, sid, Conn(fd: fd, session: sid, host: host, input: o)) }
    }

    private func handle(_ ev: String, _ kind: AgentKind, _ sid: String, _ c: Conn) {
        if let h = c.host { hosts[sid] = h }
        let p = Prefs.shared, project = ((c.input["cwd"] as? String ?? "") as NSString).lastPathComponent
        let tool = c.input["tool_name"] as? String ?? "", input = c.input["tool_input"] as? [String: Any] ?? [:]
        switch ev {
        case "Stop":
            guard p.agentReply, kind == .claude, server != nil else { close(c.fd); return }
            if let old = stops.removeValue(forKey: sid) { close(old.fd) }
            if let q = queued.removeValue(forKey: sid) { wake(c, q); return }
            stops[sid] = c; listening.insert(sid)
            if stops.count > 12, let old = stops.values.min(by: { $0.born < $1.born }) { drop(old) }
            startSweep()
            if Self.testing, (c.input["last_assistant_message"] as? String)?.contains("ABACAXI") != true {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.reply("claude:\(sid).jsonl", .claude, text: "ABACAXI pelo notch", running: false) { _ in } }
            }
        case "PreToolUse" where tool == "AskUserQuestion":
            let qs = (input["questions"] as? [[String: Any]] ?? []).compactMap { q -> AgentAsk.Question? in
                guard let t = q["question"] as? String, let os = q["options"] as? [[String: Any]], !os.isEmpty else { return nil }
                return .init(text: t, header: q["header"] as? String ?? "", options: os.map { .init(label: $0["label"] as? String ?? "", detail: $0["description"] as? String ?? "") }, multi: q["multiSelect"] as? Bool ?? false)
            }
            guard p.agentReply, !qs.isEmpty else { close(c.fd); return }
            present(c, AgentAsk(id: UUID(), kind: kind, project: project, body: .questions(qs)))
        case "PermissionRequest" where !["AskUserQuestion", "ExitPlanMode"].contains(tool):
            guard p.agentApprove else { close(c.fd); return }
            var d = input["command"] as? String ?? input["file_path"] as? String ?? input["url"] as? String ?? ""
            if let a = input["command"] as? [String] { d = a.joined(separator: " ") }
            if d.isEmpty, let j = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .withoutEscapingSlashes]) { d = String(decoding: j, as: UTF8.self) }
            present(c, AgentAsk(id: UUID(), kind: kind, project: project, body: .permission(tool: tool, detail: d)))
        default: close(c.fd)
        }
    }

    private func present(_ c: Conn, _ a: AgentAsk) {
        // já está olhando para o agente: a pergunta aparece lá, como sempre
        if let h = c.host, h.isActive, !Prefs.shared.agentAskAlways { close(c.fd); return }
        guard Settings.onboardingDone else { close(c.fd); return }
        c.ask = a; asks[a.id] = c
        AlertCenter.shared.show(.ask(a))
        if Prefs.shared.agentSound { NSSound(named: "Glass")?.play() }
        startSweep()
        if Self.testing { DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            switch a.body {
            case .questions(let q): self.answer(a, Dictionary(q.map { ($0.text, $0.options.last!.label) }, uniquingKeysWith: { x, _ in x }))
            case .permission: self.decide(a, allow: ProcessInfo.processInfo.environment["NF_AGENT_TEST"] == "allow")
            }
        } }
    }

    // MARK: respostas

    /// `answers`: texto da pergunta → resposta (rótulo da opção ou texto livre).
    func answer(_ a: AgentAsk, _ answers: [String: String]) {
        guard let c = asks[a.id] else { return }
        var input = c.input["tool_input"] as? [String: Any] ?? [:]
        input["answers"] = answers
        finish(c, ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "allow", "updatedInput": input]])
    }
    func decide(_ a: AgentAsk, allow: Bool) {
        guard let c = asks[a.id] else { return }
        let d: [String: Any] = allow ? ["behavior": "allow"] : ["behavior": "deny", "message": L("O usuário negou pelo NotchFluid.")]
        finish(c, ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": d]])
    }
    /// Deixa para responder no app do agente.
    func openInAgent(_ a: AgentAsk) {
        guard let c = asks[a.id] else { return }
        let h = c.host
        release(c); h?.activate()
    }
    private func finish(_ c: Conn, _ o: [String: Any]) {
        if let d = try? JSONSerialization.data(withJSONObject: o) { send(c.fd, Data("0 ".utf8) + d) }
        release(c)
    }
    private func release(_ c: Conn) {
        guard let a = c.ask, asks.removeValue(forKey: a.id) != nil else { return }
        close(c.fd)
        AlertCenter.shared.withdraw(a.id)
    }
    private func wake(_ c: Conn, _ text: String) {
        send(c.fd, Data(("2 " + L("Mensagem do usuário, escrita por ele no NotchFluid (app instalado no Mac dele). Trate como o próximo pedido dele nesta conversa:") + "\n\n" + text).utf8))
        close(c.fd)
    }
    private func drop(_ c: Conn) { close(c.fd); stops[c.session] = nil; listening.remove(c.session) }
    private func send(_ fd: Int32, _ d: Data) {
        d.withUnsafeBytes { p in
            var off = 0
            while off < p.count { let n = write(fd, p.baseAddress! + off, p.count - off); if n <= 0 { break }; off += n }
        }
    }

    /// Enquanto houver alguém esperando: percebe hooks que morreram (sessão fechada) e o limite de tempo das perguntas.
    private func startSweep() {
        guard sweep == nil else { return }
        sweep = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            func dead(_ c: Conn) -> Bool { var p = pollfd(fd: c.fd, events: 0, revents: 0); return (poll(&p, 1, 0) > 0 && p.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0) || Self.orphan(c.fd) }
            for c in Array(self.stops.values) where dead(c) { self.drop(c) }
            for c in Array(self.asks.values) where dead(c) || (-c.born.timeIntervalSinceNow > Self.askLimit && !AlertCenter.shared.replying) { self.release(c) }
            if self.stops.isEmpty && self.asks.isEmpty { t.invalidate(); self.sweep = nil }
        }
        sweep?.tolerance = 1
    }

    // MARK: escrever para uma sessão

    enum Sent { case sent, queued, waiting, copied }      // waiting: o Codex entrega quando a conversa for aberta
    /// `session`: id do AgentMonitor ("claude:<uuid>.jsonl", "codex:rollout-…-<uuid>.jsonl", "opencode:<id>"…).
    func reply(_ session: String, _ kind: AgentKind, text: String, running: Bool, done: @escaping (Sent) -> Void) {
        let sid = Self.sessionID(session, kind)
        if kind == .claude {
            if let c = stops.removeValue(forKey: sid) { listening.remove(sid); wake(c, text); done(.sent); return }
            if running && Prefs.shared.agentReply { queued[sid] = text; done(.queued); return }
            copy(text, sid, kind); done(.copied); return
        }
        // Antigravity e OpenCode não oferecem um jeito de escrever numa conversa aberta: texto copiado e app na frente
        guard kind == .codex else { copy(text, sid, kind); done(.copied); return }
        codexQueue(sid, text) { r in
            if r == .copied { self.copy(text, sid, kind) }
            done(r == .sent && running ? .queued : r)
        }
    }
    func cancelQueued(_ session: String, _ kind: AgentKind) { queued[Self.sessionID(session, kind)] = nil }
    func queuedText(_ session: String, _ kind: AgentKind) -> String? { queued[Self.sessionID(session, kind)] }

    static func sessionID(_ s: String, _ kind: AgentKind) -> String {
        let n = ((String(s.drop { $0 != ":" }.dropFirst())) as NSString).deletingPathExtension
        return kind == .codex ? String(n.suffix(36)) : n
    }
    private func copy(_ t: String, _ sid: String, _ kind: AgentKind) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string)
        openApp(sid, kind)
    }
    private func openApp(_ sid: String, _ kind: AgentKind) {
        if let h = hosts[sid], !h.isTerminated { h.activate(); return }
        let ids: [AgentKind: [String]] = [.claude: ["com.anthropic.claudefordesktop"], .codex: ["com.openai.codex", "com.openai.chat"],
                                          .antigravity: ["com.google.antigravity"], .opencode: ["ai.opencode.desktop"]]
        // a conversa do Antigravity pode ser do IDE, do T3 Code ou do terminal (aí não há app certo para abrir)
        let known = kind == .antigravity ? AntigravityRoot.of(sid).map { $0.app.map { [$0] } ?? [] } : nil
        for i in known ?? ids[kind] ?? [] { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: i) { NSWorkspace.shared.openApplication(at: u, configuration: .init()); return } }
    }

    /// Fila oficial do Codex: a conversa aberta recebe na hora; fechada, recebe ao ser aberta.
    private func codexQueue(_ sid: String, _ text: String, _ done: @escaping (Sent) -> Void) {
        let h = NSHomeDirectory(), dirs = ["/opt/homebrew/bin", "/usr/local/bin", "\(h)/.local/bin", "\(h)/.npm-global/bin", "\(h)/.bun/bin", "/Applications/ChatGPT.app/Contents/Resources"]
        guard let bin = dirs.map({ $0 + "/codex" }).first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { done(.copied); return }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: bin)
        p.arguments = ["queue", "--thread", sid, "--message=" + text, "--resume"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (dirs + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
        p.environment = env
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = out
        queue.async {
            var r = Sent.copied
            if (try? p.run()) != nil {
                DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if p.isRunning { p.terminate() } }
                let t = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                if p.terminationStatus == 0 { r = t.contains("could not resume") ? .waiting : .sent }
            }
            DispatchQueue.main.async { done(r) }
        }
    }

    // MARK: de onde veio

    /// O agente foi morto à força e só sobrou o nosso script esperando.
    private static func orphan(_ fd: Int32) -> Bool {
        var pid: pid_t = 0, len = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &len) == 0 else { return false }
        for _ in 0..<6 {
            guard let (parent, name) = process(pid) else { return false }
            guard ["nc", "sh", "bash", "zsh", "dash"].contains(name) else { return false }
            if parent <= 1 { return true }
            pid = parent
        }
        return false
    }
    private static func process(_ pid: pid_t) -> (parent: pid_t, name: String)? {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let name = withUnsafeBytes(of: &info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return (info.kp_eproc.e_ppid, name)
    }

    /// App (Terminal, Claude, VS Code…) em que o agente roda: sobe a árvore de processos a partir do hook.
    private static func hostApp(_ fd: Int32) -> NSRunningApplication? {
        var pid: pid_t = 0, len = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &len) == 0 else { return nil }
        for _ in 0..<20 where pid > 1 {
            if let a = NSRunningApplication(processIdentifier: pid), a.activationPolicy == .regular { return a }
            guard let p = process(pid) else { return nil }
            pid = p.parent
        }
        return nil
    }
}
