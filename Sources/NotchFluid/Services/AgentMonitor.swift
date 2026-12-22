import Foundation
import AppKit
import SwiftUI
import Combine

struct AgentSession: Identifiable, Equatable {
    let id: String            // "claude:<arquivo>" etc.
    let kind: AgentKind
    var startedAt: Date
    var project = ""          // pasta em que o agente trabalha
}

struct AgentFinish: Equatable {
    let id = UUID()
    let kind: AgentKind
    let duration: TimeInterval
    var session: AgentSession? = nil
    var date = Date()
}

/// Observação de um detector num ciclo.
private struct Obs {
    enum Status { case running, finished, aborted }
    var id: String
    var kind: AgentKind
    var status: Status
    var startedAt: Date?      // início do turno, se conhecido
    var activity: Date        // última escrita no arquivo (para o timeout de segurança)
    var endedAt: Date? = nil
    var project = ""
}

/// Detecta agentes de IA trabalhando (Claude Code, Codex, OpenCode, Antigravity) apenas LENDO os
/// arquivos de dados deles. Tudo roda numa fila `.utility`; a main só recebe mudanças.
final class AgentMonitor: ObservableObject {
    static let shared = AgentMonitor()

    @Published private(set) var running: [AgentSession] = []          // ordenado por startedAt
    @Published private(set) var finished: AgentFinish?                // dispara o toast; zera após 4 s

    @Published private(set) var recent: [AgentFinish] = []            // terminaram há pouco (uma por sessão)

    private let queue = DispatchQueue(label: "notchfluid.agents", qos: .utility)
    private var source: DispatchSourceTimer?
    private var fake = false

    // estado acessado só na fila
    private var prev: [String: AgentSession] = [:]
    private var last: [AgentKind: [Obs]] = [:]
    private var claudeCache: [String: (mtime: Date, status: Obs.Status, started: Date?)] = [:]
    private var codexCache: [String: (mtime: Date, status: Obs.Status?, started: Date?, fullScanned: Bool)] = [:]
    private var agActive: [String: Date] = [:]          // Antigravity: id → início (primeira vez visto ativo)
    private var agCache: [String: (mtime: Date, status: Obs.Status?, started: Date?, ended: Date?)] = [:]  // transcript.jsonl
    private var agAppCheckedAt = Date.distantPast
    private var agAppOpen = false
    private var openCodeNextRun = Date.distantPast
    private let fm = FileManager.default
    private let home = NSHomeDirectory()

    // MARK: - ciclo de vida

    func start() {
        guard source == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.5, repeating: 1.5, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in self?.cycle() }
        t.resume()
        source = t
    }

    /// `--fake-agent`: injeta uma sessão rodando há 75 s e, após 4 s, a finaliza (dispara o toast).
    func startFake(_ kinds: [AgentKind]) {
        guard let kind = kinds.first else { return }
        fake = true
        DispatchQueue.main.async {
            self.running = kinds.map { AgentSession(id: "fake:\($0.rawValue)", kind: $0, startedAt: Date().addingTimeInterval(-75), project: "meu-site") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                self.running = []
                let f = AgentFinish(kind: kind, duration: 79, session: AgentSession(id: "fake:\(kind.rawValue)", kind: kind, startedAt: Date(), project: "meu-site"))
                self.enqueue(f); self.recent = [f]
            }
        }
    }

    // MARK: - toast (main)

    private var toastQueue: [AgentFinish] = []
    private func enqueue(_ f: AgentFinish) {
        guard Prefs.shared.showAgents else { return }
        toastQueue.append(f)
        if finished == nil { showNext() }
    }
    private func showNext() {
        guard finished == nil, !toastQueue.isEmpty else { return }
        let f = toastQueue.removeFirst()
        withAnimation(Anim.peek) { finished = f }
        let mins = Int(f.duration) / 60, secs = Int(f.duration) % 60
        NotificationLog.shared.add(icon: "agent:\(f.kind.rawValue)", color: "FFFFFF",
                                   title: L("\(f.kind.displayName) terminou"),
                                   subtitle: L("\(f.kind.displayName) terminou em \(mins):\(String(format: "%02d", secs))"))
        Haptics.tap()
        if Prefs.shared.agentSound { NSSound(named: "Glass")?.play() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.finished == f else { return }
            withAnimation(Anim.close) { self.finished = nil }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showNext() }
        }
    }

    // MARK: - ciclo (fila utility)

    private func cycle() {
        guard !fake else { return }
        guard Prefs.shared.showAgents else {
            if !prev.isEmpty || !running.isEmpty { prev = [:]; DispatchQueue.main.async { if !self.running.isEmpty { self.running = [] } } }
            return
        }
        let now = Date()
        if let c = scanClaude(now) { last[.claude] = c }
        if let c = scanCodex(now) { last[.codex] = c }
        if let c = scanOpenCode(now) { last[.opencode] = c }
        if let c = scanAntigravity(now) { last[.antigravity] = c }

        let all = last.values.flatMap { $0 }
        let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var next: [String: AgentSession] = [:]
        for o in all where o.status == .running && now.timeIntervalSince(o.activity) <= 15 * 60 {
            next[o.id] = AgentSession(id: o.id, kind: o.kind, startedAt: o.startedAt ?? prev[o.id]?.startedAt ?? now, project: o.project)
        }
        var finishes: [AgentFinish] = []
        for (id, s) in prev where next[id] == nil {
            // só "terminou" de verdade (não sumiu por timeout / interrupção)
            if let o = byId[id], o.status == .finished {
                let end = min(now, o.endedAt ?? now)
                let dur = end.timeIntervalSince(s.startedAt)
                if dur >= 3 { finishes.append(AgentFinish(kind: s.kind, duration: dur, session: s, date: end)) }
            }
        }
        prev = next
        let sorted = next.values.sorted { $0.startedAt < $1.startedAt }
        DispatchQueue.main.async {
            if self.running != sorted { self.running = sorted }
            finishes.forEach { self.enqueue($0) }
            // voltou a trabalhar: sai de "Terminaram"
            let live = Set(sorted.map(\.id))
            let r = Array((finishes.reversed() + self.recent.filter { o in !finishes.contains { $0.session?.id == o.session?.id } })
                .filter { !live.contains($0.session?.id ?? "") }.prefix(8))
            if r != self.recent { withAnimation(Anim.tab) { self.recent = r } }
        }
    }

    // MARK: - utilidades

    private func mtime(_ path: String) -> Date? {
        (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    private func files(in dir: String, ext: String, within: TimeInterval, now: Date) -> [(path: String, mtime: Date)] {
        let url = URL(fileURLWithPath: dir)
        guard let items = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey],
                                                     options: [.skipsHiddenFiles]) else { return [] }
        var out: [(String, Date)] = []
        for u in items where u.pathExtension == ext {
            if let m = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               now.timeIntervalSince(m) <= within { out.append((u.path, m)) }
        }
        return out
    }

    /// Últimas linhas do arquivo (cauda de `bytes`), ignorando a primeira linha parcial.
    private func tailLines(_ path: String, bytes: UInt64) -> [Data] {
        guard let h = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? h.close() }
        guard let size = try? h.seekToEnd() else { return [] }
        let offset = size > bytes ? size - bytes : 0
        do { try h.seek(toOffset: offset) } catch { return [] }
        guard let data = try? h.readToEnd() else { return [] }
        var lines = data.split(separator: 0x0A, omittingEmptySubsequences: true).map { Data($0) }
        if offset > 0, !lines.isEmpty { lines.removeFirst() }
        return lines
    }

    /// Nome da pasta do projeto: o primeiro "cwd" gravado no arquivo da sessão (lido uma vez).
    private var projects: [String: String] = [:]
    private func project(_ path: String) -> String {
        if let p = projects[path] { return p }
        guard let h = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? h.close() }
        let head = (try? h.read(upToCount: 256 * 1024)) ?? Data()
        guard let r = head.range(of: Data("\"cwd\":\"".utf8)), let e = head[r.upperBound...].firstIndex(of: 0x22) else { return "" }
        let raw = "\"" + String(decoding: head[r.upperBound..<e], as: UTF8.self) + "\""
        let cwd = (try? JSONSerialization.jsonObject(with: Data(raw.utf8), options: .fragmentsAllowed)) as? String ?? ""
        if projects.count > 200 { projects = [:] }
        projects[path] = (cwd as NSString).lastPathComponent
        return projects[path]!
    }

    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let iso = ISO8601DateFormatter()
    private func parseDate(_ s: Any?) -> Date? {
        guard let s = s as? String else { return nil }
        return Self.isoFrac.date(from: s) ?? Self.iso.date(from: s)
    }
    private func json(_ d: Data) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }

    // MARK: - Claude Code

    /// ~/.claude/projects/*/*.jsonl (só o nível direto; NÃO entra em subpastas como subagents/).
    private func scanClaude(_ now: Date) -> [Obs]? {
        let root = AgentKind.claude.dataPath
        guard let projects = try? fm.contentsOfDirectory(atPath: root) else { return [] }
        var out: [Obs] = []
        var seen = Set<String>()
        for p in projects {
            for f in files(in: root + "/" + p, ext: "jsonl", within: 30 * 60, now: now) {
                seen.insert(f.path)
                var entry = claudeCache[f.path]
                if entry == nil || entry!.mtime != f.mtime {
                    let parsed = parseClaude(f.path)
                    if let parsed {
                        entry = (f.mtime, parsed.status, parsed.started ?? entry?.started)
                    } else if entry == nil {
                        entry = nil
                    } else {
                        entry = (f.mtime, entry!.status, entry!.started)
                    }
                    claudeCache[f.path] = entry
                }
                guard let e = entry else { continue }
                out.append(Obs(id: "claude:" + (f.path as NSString).lastPathComponent, kind: .claude, status: e.status,
                               startedAt: e.started, activity: f.mtime, endedAt: f.mtime, project: project(f.path)))
            }
        }
        claudeCache = claudeCache.filter { seen.contains($0.key) }
        return out
    }

    private func parseClaude(_ path: String) -> (status: Obs.Status, started: Date?)? {
        for bytes in [UInt64(64 * 1024), UInt64(1024 * 1024)] {
            let lines = tailLines(path, bytes: bytes)
            var status: Obs.Status?
            var started: Date?
            var localOutput = false        // vimos a saída de um comando local logo depois desta linha
            for l in lines.reversed() {
                guard let o = json(l), let type = o["type"] as? String, type == "user" || type == "assistant" else { continue }
                if (o["isSidechain"] as? Bool) == true { continue }
                let msg = o["message"] as? [String: Any]
                var userText: String?          // texto do prompt (nil se for tool_result)
                if type == "user" {
                    if let s = msg?["content"] as? String { userText = s }
                    else if let arr = msg?["content"] as? [[String: Any]] {
                        if !arr.contains(where: { ($0["type"] as? String) == "tool_result" }) {
                            userText = arr.compactMap { $0["text"] as? String }.joined(separator: " ")
                        }
                    }
                    // comandos locais (/model, /plugin, /clear…) não iniciam turno: o arquivo grava
                    // caveat, <command-name> e <local-command-stdout>. O <command-name> só é pulado
                    // quando vem com saída local; um /skill sem saída é um prompt de verdade.
                    if let t = userText {
                        if t.hasPrefix("<local-command-stdout") || t.hasPrefix("<local-command-stderr") { localOutput = true; continue }
                        if t.hasPrefix("<local-command") { continue }
                        if t.hasPrefix("<command-name>") && localOutput { localOutput = false; continue }
                    }
                    localOutput = false
                }
                if status == nil {
                    if type == "assistant" {
                        let sr = msg?["stop_reason"] as? String
                        status = (sr == "end_turn" || sr == "stop_sequence" || sr == "max_tokens") ? .finished : .running
                    } else if let t = userText, t.hasPrefix("[Request interrupted") {
                        status = .aborted
                    } else {
                        status = .running
                    }
                }
                if let t = userText, !t.hasPrefix("[Request interrupted") { started = parseDate(o["timestamp"]); break }
            }
            if let s = status, started != nil || bytes > 64 * 1024 || lines.count < 2 { return (s, started) }
            if status != nil && bytes == 64 * 1024 && started == nil { continue }   // tenta de novo com cauda maior
        }
        return nil
    }

    // MARK: - Codex

    private func scanCodex(_ now: Date) -> [Obs]? {
        let root = AgentKind.codex.dataPath
        let cal = Calendar.current
        var dirs: [String] = []
        for back in 0...1 {
            guard let d = cal.date(byAdding: .day, value: -back, to: now) else { continue }
            let c = cal.dateComponents([.year, .month, .day], from: d)
            dirs.append(String(format: "%@/%04d/%02d/%02d", root, c.year!, c.month!, c.day!))
        }
        var out: [Obs] = []
        var seen = Set<String>()
        for dir in dirs {
            for f in files(in: dir, ext: "jsonl", within: 30 * 60, now: now) where (f.path as NSString).lastPathComponent.hasPrefix("rollout-") {
                seen.insert(f.path)
                var entry = codexCache[f.path]
                if entry == nil || entry!.mtime != f.mtime {
                    if let r = parseCodex(f.path) {
                        entry = (f.mtime, r.status, r.started, entry?.fullScanned ?? false)
                    } else if let prev = entry, prev.status != nil || prev.fullScanned {
                        // a cauda só tem conteúdo da tarefa (prints, saídas longas): mantém o último status
                        entry = (f.mtime, prev.status, prev.started, prev.fullScanned)
                    } else {
                        // primeira vez sem marca na cauda: procura a última marca no arquivo inteiro (uma vez)
                        let r = scanCodexFull(f.path)
                        entry = (f.mtime, r?.status, r?.started, true)
                    }
                    codexCache[f.path] = entry
                }
                guard let e = entry, let st = e.status else { continue }
                out.append(Obs(id: "codex:" + (f.path as NSString).lastPathComponent, kind: .codex, status: st,
                               startedAt: e.started, activity: f.mtime, endedAt: f.mtime, project: project(f.path)))
            }
        }
        codexCache = codexCache.filter { seen.contains($0.key) }
        return out
    }

    private func parseCodex(_ path: String) -> (status: Obs.Status, started: Date?)? {
        for bytes in [UInt64(64 * 1024), UInt64(1024 * 1024)] {
            for l in tailLines(path, bytes: bytes).reversed() {
                guard let o = json(l), (o["type"] as? String) == "event_msg",
                      let pl = o["payload"] as? [String: Any], let t = pl["type"] as? String else { continue }
                switch t {
                case "task_started":  return (.running, parseDate(o["timestamp"]))
                case "task_complete": return (.finished, nil)
                case "turn_aborted":  return (.aborted, nil)
                default: continue
                }
            }
        }
        return nil
    }

    /// Procura a última marca de tarefa no arquivo inteiro (mapeado em memória, sem decodificar tudo).
    /// Usado quando a tarefa escreveu tanto que o `task_started` saiu da cauda lida por `parseCodex`.
    /// O padrão sem barras não casa com o mesmo texto escapado dentro do conteúdo de mensagens.
    private func scanCodexFull(_ path: String) -> (status: Obs.Status, started: Date?)? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return nil }
        let marks: [(String, Obs.Status)] = [("\"type\":\"task_started\"", .running),
                                             ("\"type\":\"task_complete\"", .finished),
                                             ("\"type\":\"turn_aborted\"", .aborted)]
        var best: (range: Range<Data.Index>, status: Obs.Status)?
        for (m, st) in marks {
            if let r = data.range(of: Data(m.utf8), options: .backwards),
               best == nil || r.lowerBound > best!.range.lowerBound { best = (r, st) }
        }
        guard let best else { return nil }
        let nl = UInt8(0x0A)
        let start = data[..<best.range.lowerBound].lastIndex(of: nl).map { $0 + 1 } ?? data.startIndex
        let end = data[best.range.upperBound...].firstIndex(of: nl) ?? data.endIndex
        guard let o = json(Data(data[start..<end])), (o["type"] as? String) == "event_msg" else { return nil }
        return (best.status, best.status == .running ? parseDate(o["timestamp"]) : nil)
    }

    // MARK: - OpenCode (SQLite via /usr/bin/sqlite3 -readonly)

    private func scanOpenCode(_ now: Date) -> [Obs]? {
        let dir = AgentKind.opencode.dataPath
        let db = dir + "/opencode.db"
        let recent = [db, db + "-wal"].compactMap { mtime($0) }.contains { now.timeIntervalSince($0) <= 30 * 60 }
        guard recent else { return [] }
        guard now >= openCodeNextRun else { return nil }          // mantém o estado anterior
        let sql = "select session_id, time_created, json_extract(data,'$.time.completed') as done " +
            "from message where json_extract(data,'$.role')='assistant' " +
            "and time_created > (strftime('%s','now')-1800)*1000 order by time_created desc limit 20"
        let t0 = Date()
        let data = runSQLite(db, sql)
        // se a consulta for cara (banco grande), espaça os ciclos
        openCodeNextRun = Date().addingTimeInterval(max(0, Date().timeIntervalSince(t0) * 4 - 1.5))
        guard let data else { return nil }                        // banco travado → mantém o estado anterior
        if data.isEmpty { return [] }
        guard let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        var seen = Set<String>()
        var out: [Obs] = []
        for r in rows {                                           // já vem da mais recente para a mais antiga
            guard let sid = r["session_id"] as? String, !seen.contains(sid) else { continue }
            seen.insert(sid)
            let created = Date(timeIntervalSince1970: ((r["time_created"] as? Double) ?? 0) / 1000)
            let done = r["done"]
            let isDone = !(done == nil || done is NSNull)
            var o = Obs(id: "opencode:" + sid, kind: .opencode, status: isDone ? .finished : .running,
                        startedAt: created, activity: created)
            if let d = done as? Double { o.activity = Date(timeIntervalSince1970: d / 1000); o.endedAt = o.activity }
            out.append(o)
        }
        return out
    }

    private func runSQLite(_ db: String, _ sql: String) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        p.arguments = ["-readonly", "-json", db, sql]
        let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 4) { if p.isRunning { p.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }

    // MARK: - Antigravity

    /// Formato atual: cada conversa grava os passos em brain/<uuid>/.system_generated/logs/transcript.jsonl.
    /// Início do turno = último `USER_INPUT`; fim = `PLANNER_RESPONSE` concluído sem chamar ferramenta.
    /// Formato antigo (conversations/<uuid>.pb): sem marcador de fim, cai na heurística por tempo de escrita.
    private func scanAntigravity(_ now: Date) -> [Obs]? {
        // NSWorkspace.runningApplications é caro: reavalia só a cada 10 s
        if now.timeIntervalSince(agAppCheckedAt) >= 10 {
            agAppCheckedAt = now
            agAppOpen = NSWorkspace.shared.runningApplications.contains {
                ($0.bundleIdentifier?.lowercased().contains("antigravity") ?? false) || $0.localizedName?.lowercased().contains("antigravity") == true
            }
        }
        guard agAppOpen else {
            agActive.removeAll()
            agCache.removeAll()
            return []
        }
        let root = AgentKind.antigravity.dataPath
        var out: [Obs] = []

        // formato atual: transcript.jsonl
        var handled = Set<String>()
        var seen = Set<String>()
        for uuid in (try? fm.contentsOfDirectory(atPath: root + "/brain")) ?? [] {
            let path = root + "/brain/" + uuid + "/.system_generated/logs/transcript.jsonl"
            guard let m = mtime(path), now.timeIntervalSince(m) <= 30 * 60 else { continue }
            seen.insert(path)
            handled.insert(uuid)
            var entry = agCache[path]
            if entry == nil || entry!.mtime != m {
                let r = parseAntigravity(path, knownStart: entry?.started)
                entry = (m, r?.status ?? entry?.status, r?.started ?? entry?.started, r?.ended)
                agCache[path] = entry
            }
            guard let e = entry, let st = e.status else { continue }
            out.append(Obs(id: "antigravity:" + uuid, kind: .antigravity, status: st, startedAt: e.started,
                           activity: m, endedAt: st == .finished ? (e.ended ?? m) : nil))
        }
        agCache = agCache.filter { seen.contains($0.key) }

        // formato antigo (.pb): APROXIMADO. "Rodando" quando o arquivo foi modificado há < 6 s e
        // "terminado" após ≥ 20 s sem escrita. Um comando longo sem escrita pode gerar "terminou" cedo demais.
        var live = Set<String>()
        for f in files(in: root + "/conversations", ext: "pb", within: 120, now: now) {
            let uuid = ((f.path as NSString).lastPathComponent as NSString).deletingPathExtension
            guard !handled.contains(uuid) else { continue }
            // atividade = a mais recente entre o .pb e os arquivos rasos de brain/<uuid>/
            var newest = f.mtime
            if let items = try? fm.contentsOfDirectory(atPath: root + "/brain/" + uuid) {
                for i in items { if let m = mtime(root + "/brain/" + uuid + "/" + i), m > newest { newest = m } }
            }
            let age = now.timeIntervalSince(newest)
            let id = "antigravity:" + uuid
            live.insert(id)
            if age < 6 {
                if agActive[id] == nil { agActive[id] = now }
                out.append(Obs(id: id, kind: .antigravity, status: .running, startedAt: agActive[id], activity: newest))
            } else if let start = agActive[id] {
                if age >= 20 {
                    agActive[id] = nil
                    out.append(Obs(id: id, kind: .antigravity, status: .finished, startedAt: start, activity: newest, endedAt: newest))
                } else {
                    out.append(Obs(id: id, kind: .antigravity, status: .running, startedAt: start, activity: newest))
                }
            }
        }
        // conversa que sumiu da janela de 2 min enquanto ativa: encerra
        for id in agActive.keys where !live.contains(id) {
            if let s = agActive[id] { out.append(Obs(id: id, kind: .antigravity, status: .finished, startedAt: s, activity: now.addingTimeInterval(-20), endedAt: now.addingTimeInterval(-20))) }
            agActive[id] = nil
        }
        return out
    }

    private static let agUserMark = Data("\"type\":\"USER_INPUT\"".utf8)

    /// Status do último turno de um transcript.jsonl do Antigravity.
    private func parseAntigravity(_ path: String, knownStart: Date?) -> (status: Obs.Status, started: Date?, ended: Date?)? {
        var status: Obs.Status?
        var started: Date?
        for l in tailLines(path, bytes: 256 * 1024).reversed() {
            if status == nil {
                // última linha completa decide o estado (a que está sendo escrita pode estar cortada)
                guard let o = json(l), let type = o["type"] as? String else { continue }
                if type == "PLANNER_RESPONSE", (o["status"] as? String) == "DONE",
                   ((o["tool_calls"] as? [Any])?.isEmpty ?? true) {
                    return (.finished, nil, parseDate(o["created_at"]))
                }
                status = .running
                if type == "USER_INPUT" { started = parseDate(o["created_at"]); break }
                continue
            }
            if l.range(of: Self.agUserMark) != nil, let o = json(l), (o["type"] as? String) == "USER_INPUT" {
                started = parseDate(o["created_at"])
                break
            }
        }
        guard let status else { return nil }
        if started == nil { started = knownStart ?? lastJSONLine(path, containing: Self.agUserMark).flatMap { parseDate($0["created_at"]) } }
        return (status, started, nil)
    }

    /// Última linha JSON do arquivo que contém `marker` (arquivo mapeado em memória, sem decodificar tudo).
    private func lastJSONLine(_ path: String, containing marker: Data) -> [String: Any]? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped),
              let r = data.range(of: marker, options: .backwards) else { return nil }
        let start = data[..<r.lowerBound].lastIndex(of: 0x0A).map { $0 + 1 } ?? data.startIndex
        let end = data[r.upperBound...].firstIndex(of: 0x0A) ?? data.endIndex
        return json(Data(data[start..<end]))
    }
}
