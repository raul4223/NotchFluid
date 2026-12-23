import Foundation

/// Correção à mão da letra que o app fez. Os tempos ficam como estão; só um verso dividido ganha um tempo novo, estimado.
/// Vive fora da tela: sair da tela cheia no meio da correção não perde nada.
final class LyricsEditor: ObservableObject {
    static let shared = LyricsEditor()
    struct Row: Identifiable, Equatable { let id: Int; var time: Double, text: String, guessed: Bool; var edited = false }
    /// Versos parecidos com o que acabou de ser corrigido, para consertar todos de uma vez.
    struct Similar: Equatable { let text: String; var rows: [(id: Int, on: Bool)]
        static func == (a: Self, b: Self) -> Bool { a.text == b.text && a.rows.map(\.id) == b.rows.map(\.id) && a.rows.map(\.on) == b.rows.map(\.on) }
    }

    @Published private(set) var active = false
    @Published private(set) var rows: [Row] = []
    @Published var similar: Similar?
    @Published private(set) var undo: [Row]?
    private(set) var track = TrackKey(title: "", artist: "", album: "", duration: 0), title = ""
    private var original: [Row] = [], next = 0
    private var saving = false          // clicou em Salvar e falta responder sobre os parecidos
    private var editing: (id: Int, text: String)?

    /// Colando a letra inteira, em vez de corrigir verso a verso.
    @Published private(set) var pasting = false
    @Published var draft = "" { didSet { if mismatch { mismatch = false } } }
    /// A letra colada não combina com o que o app ouviu nesta música.
    @Published private(set) var mismatch = false
    private var draftStart = ""
    var draftReady: Bool { draft.split(separator: "\n").filter { !LyricAligner.split(String($0)).isEmpty }.count >= 4 }

    func openPaste(_ text: String, track: TrackKey, title: String) {
        guard !active else { return }
        self.track = track; self.title = title; draft = text; draftStart = text; mismatch = false; pasting = true; active = true
    }
    /// Da correção para a letra inteira; cancelar volta para os versos.
    func pasteInstead() { commit(); similar = nil; draft = ""; draftStart = ""; mismatch = false; pasting = true }
    func cancelPaste() { if rows.isEmpty { close() } else { pasting = false; draft = "" } }
    func usePasted(force: Bool = false) {
        guard draftReady else { return }
        if LyricsService.shared.add(draft, for: track, force: force) == .mismatch { mismatch = true } else { close() }
    }

    var changed: Bool { pasting && draft != draftStart || rows.map { [$0.text, "\($0.time)"] } != original.map { [$0.text, "\($0.time)"] } }
    var canSave: Bool { changed && !result.isEmpty }
    /// O que vai para o disco: sem os versos vazios.
    var result: [LyricLine] {
        rows.compactMap { r in
            let t = r.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return t.isEmpty ? nil : LyricLine(time: r.time, text: t, guessed: r.guessed && !r.edited)
        }
    }

    func open(_ lines: [LyricLine], track: TrackKey, title: String) {
        guard !active, !lines.isEmpty, track.duration > 0 else { return }       // já há uma correção aberta: não joga fora
        self.track = track; self.title = title; similar = nil; undo = nil; editing = nil; saving = false
        next = lines.count
        rows = lines.enumerated().map { Row(id: $0, time: $1.time ?? 0, text: $1.text, guessed: $1.guessed) }
        original = rows; active = true
    }
    func close() { active = false; pasting = false; draft = ""; mismatch = false; rows = []; original = []; similar = nil; undo = nil; editing = nil; saving = false }
    /// Antes de guardar, oferece consertar os parecidos com o último verso mexido; a resposta conclui.
    func save() {
        let asked = similar != nil
        commit()
        guard canSave else { return }
        if similar != nil, !asked { saving = true; return }
        LyricsService.shared.correct(result, for: track); close()
    }

    // MARK: texto

    func set(_ id: Int, _ text: String) {
        guard let i = at(id), rows[i].text != text else { return }
        saving = false
        if editing?.id != id { commit(); editing = (id, rows[i].text) }
        rows[i].text = text; rows[i].edited = true
        if undo != nil { undo = nil }          // desfazer agora levaria junto o que foi digitado
    }
    /// Saiu do verso: procura os parecidos com o que estava escrito, ou com o que ficou.
    func commit() {
        guard let e = editing else { return }
        editing = nil
        guard let i = at(e.id) else { return }
        let new = rows[i].text.trimmingCharacters(in: .whitespaces)
        guard !new.isEmpty, new != e.text else { return }
        let found = rows.compactMap { r -> (id: Int, on: Bool)? in
            guard r.id != e.id, !r.edited, r.text != new, r.text != "♪" else { return nil }
            let s = max(Self.likeness(r.text, e.text), Self.likeness(r.text, new))
            return s >= 0.62 ? (r.id, s >= 0.74) : nil
        }
        similar = found.isEmpty ? nil : Similar(text: new, rows: found)
    }
    func fixSimilar() {
        guard let s = similar else { return }
        undo = rows
        for x in s.rows where x.on { if let i = at(x.id) { rows[i].text = s.text; rows[i].edited = true } }
        answered()
    }
    func skipSimilar() { answered() }
    private func answered() { similar = nil; if saving { save() } }
    /// 0 a 1, pelas letras, sem acento nem pontuação.
    static func likeness(_ a: String, _ b: String) -> Double {
        let x = Array(LyricAligner.split(a).joined(separator: " ").unicodeScalars), y = Array(LyricAligner.split(b).joined(separator: " ").unicodeScalars)
        guard min(x.count, y.count) >= 4 else { return x == y && !x.isEmpty ? 1 : 0 }
        var d = Array(0...y.count)
        for i in 1...x.count {
            var diag = d[0]; d[0] = i
            for j in 1...y.count { let up = d[j]; d[j] = min(up + 1, d[j - 1] + 1, diag + (x[i - 1] == y[j - 1] ? 0 : 1)); diag = up }
        }
        return 1 - Double(d[y.count]) / Double(max(x.count, y.count))
    }

    // MARK: versos

    func text(_ id: Int) -> String { at(id).map { rows[$0].text } ?? "" }
    func isLast(_ id: Int) -> Bool { rows.last?.id == id }
    func after(_ id: Int) -> Int? { at(id).flatMap { $0 + 1 < rows.count ? rows[$0 + 1].id : nil } }

    /// Divide no cursor. O tempo da segunda parte sai da proporção de letras; os botões de meio segundo acertam o resto.
    @discardableResult func split(_ id: Int, at offset: Int) -> Int? {
        guard let i = at(id) else { return nil }
        let t = rows[i].text, cut = t.index(t.startIndex, offsetBy: min(max(offset, 0), t.count))
        let a = t[..<cut].trimmingCharacters(in: .whitespaces), b = t[cut...].trimmingCharacters(in: .whitespaces)
        guard !a.isEmpty, !b.isEmpty else { return nil }
        step()
        // antes de uma pausa longa, o verso não dura até o próximo: umas 5 letras por segundo
        let room = i + 1 < rows.count ? rows[i + 1].time - rows[i].time : .infinity
        let span = min(max(room, 0), max(2, Double(t.count) * 0.2))
        let n = Row(id: next, time: round2(rows[i].time + span * Double(a.count) / Double(a.count + b.count)), text: b, guessed: rows[i].guessed, edited: rows[i].edited)
        next += 1; rows[i].text = a; rows.insert(n, at: i + 1)
        return n.id
    }
    func join(_ id: Int) {
        guard let i = at(id), i + 1 < rows.count else { return }
        step()
        let n = rows.remove(at: i + 1), parts = [rows[i].text, n.text].filter { $0 != "♪" && !$0.isEmpty }
        rows[i].text = parts.isEmpty ? "♪" : parts.joined(separator: " ")
        rows[i].guessed = rows[i].guessed || n.guessed; rows[i].edited = rows[i].edited && n.edited
    }
    func remove(_ id: Int) { guard let i = at(id), rows.count > 1 else { return }; step(); rows.remove(at: i) }
    /// Adianta ou atrasa o verso, sem passar dos vizinhos.
    func shift(_ id: Int, _ by: Double) {
        guard let i = at(id) else { return }
        let lo = i > 0 ? rows[i - 1].time + 0.1 : 0, hi = i + 1 < rows.count ? rows[i + 1].time - 0.1 : track.duration
        guard lo <= hi else { return }
        rows[i].time = round2(min(max(rows[i].time + by, lo), hi))
        if undo != nil { undo = nil }
    }
    func undoLast() { if let u = undo { rows = u; undo = nil; similar = nil } }

    private func step() { commit(); similar = nil; undo = rows }
    private func at(_ id: Int) -> Int? { rows.firstIndex { $0.id == id } }
    private func round2(_ x: Double) -> Double { (x * 100).rounded() / 100 }
}
