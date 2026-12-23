import Foundation

/// Casa palavras ouvidas (com o tempo de cada uma) com a letra escrita. Dá o
/// começo de cada linha, na ordem cantada. Pular uma palavra da letra ou do que foi
/// ouvido custa pontos; é isso que evita confundir um refrão com a repetição seguinte. Depois de um silêncio, pular
/// letra custa menos. Ir para o começo de qualquer linha também é permitido, por um preço: é assim que ele acompanha
/// quem repete um refrão escrito uma vez só ou canta em outra ordem. Pesos escolhidos com quatro músicas de estilos diferentes.
struct LyricAligner {
    /// `raw`: como o reconhecedor escreveu, com acento e pontuação (vazio nas partes seguintes de "dá-me").
    struct Heard {
        let word: String, time: Double
        var raw = "", confidence = 1.0
    }
    private struct Word { let id: Int; let line: Int }

    private static let skipLyric: Float = 0.2, skipHeard: Float = 0.5, jump: Float = 3
    private static let sure = 0.35             // confiança média mínima para escrever o que não está na letra
    private static let maxGuess = 25.0         // vão maior que isso (s) fica sem letra, em vez de inventar
    private let words: [Word], vocab: [[Character]], firstWord: [Int: Int], lineStarts: [Int]
    private var score: [Float]
    private var steps: [[UInt8]] = []          // 0 = ignora a ouvida, 1 = casou, 2 = pula palavra da letra; +4 = chegou aqui saltando
    private var jumpFrom: [Int] = []           // de onde saiu o salto, por palavra ouvida
    private(set) var heard: [Heard] = []
    private var similar: [String: [Float]] = [:]

    init(lines: [String]) {
        var ids: [String: Int] = [:], vocab: [[Character]] = [], words: [Word] = [], first: [Int: Int] = [:]
        for (i, l) in lines.enumerated() where !Self.isTag(l) {
            for w in Self.split(l) {
                let id = ids[w] ?? { ids[w] = vocab.count; vocab.append(Array(w)); return vocab.count - 1 }()
                if first[i] == nil { first[i] = words.count }
                words.append(Word(id: id, line: i))
            }
        }
        self.words = words; self.vocab = vocab; firstWord = first; lineStarts = first.values.sorted()
        score = (0...words.count).map { -Self.skipLyric * 0.3 * Float($0) }
    }

    /// "[Refrão]" e afins não são cantados.
    private static func isTag(_ l: String) -> Bool { l.hasPrefix("[") && l.hasSuffix("]") }
    static func split(_ s: String) -> [String] {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased()
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    mutating func add(_ ws: [Heard]) {
        for w in ws {
            var s = [UInt8](repeating: 0, count: words.count + 1)
            jumpFrom.append(best(score))
            score = next(score, after: heard.last?.time ?? 0, w, &s)
            steps.append(s); heard.append(w)
        }
    }

    private func best(_ r: [Float]) -> Int { r.indices.max { r[$0] < r[$1] } ?? 0 }

    private mutating func next(_ old: [Float], after last: Double, _ h: Heard, _ step: inout [UInt8]) -> [Float] {
        let gap = Float(max(0, h.time - last)), skip = Self.skipLyric * (gap > 1.5 ? 1.5 / gap : 1)
        let weight: Float = h.word.count <= 2 ? 0.3 : 1, drop = Self.skipHeard * weight
        let sim = similarity(h.word)
        var prev = old
        let top = (old.max() ?? 0) - Self.jump
        for j in lineStarts where top > prev[j] { prev[j] = top; step[j] = 4 }
        var out = prev
        out[0] = prev[0] - drop
        for j in 1..<max(prev.count, 1) {
            var v = prev[j] - drop, k: UInt8 = 0
            let q = sim[words[j - 1].id]
            if q > 0, prev[j - 1] + q * weight >= v { v = prev[j - 1] + q * weight; k = 1 }
            if out[j - 1] - skip > v { v = out[j - 1] - skip; k = 2 }
            out[j] = v; step[j] |= k
        }
        return out
    }

    private mutating func similarity(_ w: String) -> [Float] {
        if let s = similar[w] { return s }
        let a = Array(w), s = vocab.map { Self.similarity(a, $0) }
        similar[w] = s
        return s
    }
    /// 1 = igual; abaixo de 0,6 conta como outra palavra.
    private static func similarity(_ a: [Character], _ b: [Character]) -> Float {
        if a == b { return 1 }
        guard min(a.count, b.count) >= 3 else { return 0 }
        var d = Array(0...b.count)
        for i in 1...a.count {
            var diag = d[0]; d[0] = i
            for j in 1...b.count { let up = d[j]; d[j] = min(up + 1, d[j - 1] + 1, diag + (a[i - 1] == b[j - 1] ? 0 : 1)); diag = up }
        }
        let r = 1 - Float(d[b.count]) / Float(max(a.count, b.count))
        return r >= 0.6 ? r : 0
    }

    // MARK: fim da música

    /// Uma linha na ordem em que foi cantada (a mesma pode aparecer várias vezes).
    /// heard = false: estimada entre as vizinhas. `said`: trecho cantado que não está na letra (line = -1), como foi ouvido.
    struct Sung { let line: Int, start: Double, heard: Bool, end: Double; var said: String? = nil }

    struct Timeline {
        var sung: [Sung] = []
        var lines = 0, confidence = 0.0, words = 0.0, known = 0.0, covered = 0.0
        /// Só vale guardar o que dá para confiar. Nas gravações de teste, letra certa ouviu 83% ou mais das palavras das
        /// linhas (`words`). `known`: quanto do que foi ouvido está na letra (o resto é improviso); letra trocada fica
        /// perto de zero. `covered`: quanto da letra foi cantado.
        var reliable: Bool { lines >= 6 && clear && covered >= 0.5 }
        /// Música sem letra na base: tudo é transcrição, então só vale se o reconhecedor estava seguro. Idioma errado ou
        /// voz encoberta derrubam a confiança.
        func transcribed(atLeast n: Int) -> Bool { sung.filter { $0.said != nil }.count >= n && confidence >= 0.6 }
        /// Sem exigir quanto da letra passou: para quem ouviu só uma parte da música.
        /// Com a letra quase toda cantada, um pouco mais de palavras mal ouvidas não põe em dúvida que é ela.
        /// A pessoa colou a letra e disse que é esta: basta não ser a de outra música (nos testes, `known` até 0,09).
        var trusted: Bool { lines >= 6 && words >= 0.6 && known >= 0.4 }
        var clear: Bool { lines >= 2 && words >= 0.8 && known >= 0.3 || lines >= 12 && words >= 0.7 && known >= 0.5 && covered >= 0.85 }
    }

    /// Quantas palavras foram ouvidas nesse intervalo.
    private func heardCount(from a: Double, to b: Double) -> Int { heard.reduce(0) { $0 + ($1.time >= a && $1.time <= b ? 1 : 0) } }

    private struct Visit { let line: Int, jumped: Bool; var words: [(index: Int, heard: Heard)] }

    func timeline() -> Timeline {
        // caminho de volta: as linhas visitadas, na ordem cantada
        var path: [(Int, Heard)?] = [], i = heard.count, j = best(score)
        while i > 0 {
            let s = steps[i - 1][j]
            if j > 0, s & 3 == 2 { j -= 1; continue }
            if j > 0, s & 3 == 1 { path.append((j - 1, heard[i - 1])); j -= 1 }
            i -= 1
            if steps[i][j] & 4 != 0 { path.append(nil); j = jumpFrom[i] }       // nil = salto
        }
        path.reverse()
        var visits: [Visit] = [], jumped = true, rates: [Double] = [], last: (Int, Heard)?
        for x in path {
            guard let (k, h) = x else { jumped = true; last = nil; continue }
            if let l = last, (1...2).contains(k - l.0) { rates.append((h.time - l.1.time) / Double(k - l.0)) }
            last = (k, h)
            if jumped || visits.last?.line != words[k].line { visits.append(Visit(line: words[k].line, jumped: jumped, words: [])) }
            visits[visits.count - 1].words.append((k, h)); jumped = false
        }
        rates = rates.filter { $0 > 0.05 && $0 < 2 }.sorted()
        let pace = rates.isEmpty ? 0.4 : rates[rates.count / 2]
        var size: [Int: Int] = [:]
        for w in words { size[w.line, default: 0] += 1 }

        var r = Timeline(), before: Sung?, matched = 0, inLyrics = 0, expected = 0, linesHeard = Set<String>()
        let order = firstWord.keys.sorted(), text = { (l: Int) in self.words[self.firstWord[l]!..<self.firstWord[l]! + size[l]!].map { "\($0.id)" }.joined(separator: " ") }
        let long = { (h: Heard) in h.word.count > 2 }
        var taken = [Bool](repeating: false, count: heard.count)      // palavras que já pertencem a uma linha da letra
        for v in visits {
            let first = firstWord[v.line]!, n = size[v.line]!
            // pouca evidência: uma palavra solta não prova que a linha foi cantada
            if v.jumped, Double(v.words.count) < max(2, 0.4 * Double(n)) { continue }
            if n > 1, !v.words.contains(where: { $0.heard.word.count > 2 }) { continue }
            // depois de um salto ou de muito tempo fora da letra, exige mais: metade das palavras longas da linha
            if v.jumped || v.words[0].heard.time - (before?.end ?? 0) > 10 {
                let all = (first..<first + n).filter { vocab[words[$0].id].count > 2 }.count
                if Double(v.words.filter { vocab[words[$0.index].id].count > 2 }.count) < 0.5 * Double(all) { continue }
            }
            // fala ou improviso: as palavras casadas vêm espalhadas no meio de muitas outras que não são da linha
            let said = heardCount(from: v.words[0].heard.time, to: v.words.last!.heard.time)
            if n > 2, v.words.count < 2 || Double(v.words.count) < 0.5 * Double(said) { continue }
            let c = v.words.filter { $0.index - first < 4 }.map { $0.heard.time - Double($0.index - first) * pace }
            // o reconhecedor às vezes estica a primeira palavra para dentro da pausa anterior: a segunda corrige
            let start = c.count > 1 ? max(c[0], c[1] - 0.3) : c.first ?? v.words[0].heard.time - Double(v.words[0].index - first) * pace
            if let b = before, v.line > b.line, !v.jumped {
                let mid = order.filter { $0 > b.line && $0 < v.line }, from = firstWord[b.line]!, span = start - b.start, total = Double(first - from)
                // linhas não ouvidas no meio: entram só se houve tempo para cantá-las
                // e se o que se ouviu nesse tempo não foi outra coisa
                let other = heardCount(from: b.end + 0.01, to: v.words[0].heard.time - 0.01), room = mid.reduce(0) { $0 + size[$1]! }
                if !mid.isEmpty, span >= 0.6 * total * pace, span <= Self.maxGuess, other <= room {
                    for l in mid { r.sung.append(Sung(line: l, start: b.start + span * Double(firstWord[l]! - from) / total, heard: false, end: 0)) }
                    take(&taken, from: b.end, to: v.words[0].heard.time)
                }
            }
            let s = Sung(line: v.line, start: max(0, start, before?.start ?? 0), heard: true, end: v.words.last!.heard.time)
            r.sung.append(s); before = s
            // pontas da linha que o reconhecedor entendeu errado: não são improviso
            let miss = (Double(v.words[0].index - first), Double(first + n - 1 - v.words.last!.index)), reach = { (k: Double) in k > 0 ? k * pace * 1.5 + 0.5 : 0 }
            take(&taken, from: v.words[0].heard.time - reach(miss.0), to: s.end + reach(miss.1))
            r.lines += 1; expected += n; matched += v.words.count; inLyrics += v.words.filter { long($0.heard) }.count; linesHeard.insert(text(v.line))
        }
        let times = path.compactMap { $0?.1.time }
        if let a = times.first, let b = times.last {
            r.known = Double(inLyrics) / Double(max(1, heard.filter { $0.time >= a && $0.time <= b && long($0) }.count))
        }
        r.confidence = heard.reduce(0) { $0 + $1.confidence } / Double(max(1, heard.count))
        r.words = Double(matched) / Double(max(1, expected))
        r.sung = (r.sung + extras(taken)).sorted { $0.start < $1.start }
        r.covered = Double(linesHeard.count) / Double(max(1, Set(order.map(text)).count))
        return r
    }

    private static let names: Set<String> = ["i", "im", "ill", "ive", "id", "deus", "senhor", "jesus", "cristo", "espirito", "santo", "pai", "ti", "teu", "tua",
                                             "teus", "tuas", "tu", "ele", "god", "lord", "christ", "holy", "spirit", "you", "your", "he", "him", "his", "dios", "senor"]
    private static func startsVerse(_ h: Heard) -> Bool { h.raw.first?.isUppercase == true && !names.contains(h.word) }
    /// Corta um trecho ouvido onde o cantor respira: a maior pausa, ajudada pela pontuação. Evita linha terminando em
    /// palavra de ligação ("que a", "of the") e sobra de uma palavra só.
    private static func phrases(_ r: [Heard]) -> [[Heard]] {
        // palavras inteiras: as partes seguintes de "dá-me" têm `raw` vazio e não se separam da primeira
        let starts = r.indices.filter { $0 == 0 || !r[$0].raw.isEmpty }, n = starts.count
        guard n >= 4 else { return [r] }
        // o reconhecedor põe maiúscula onde acha que começa uma frase; em alemão, onde todo substantivo tem, não diz nada
        let verses = starts.filter { startsVerse(r[$0]) }.count * 3 <= n
        var best = (score: -Double.infinity, at: 0, pause: 0.0)
        for k in 2...(n - 2) {
            let i = starts[k], w = r[i - 1], last = r[starts[k - 1]].raw
            let pause = r[i].time - w.time - 0.07 * Double(w.word.count)
            var s = min(pause, 3)
            if let c = last.last { if ".!?".contains(c) { s += 1.5 } else if ",;:".contains(c) { s += 0.7 } }
            if last.last?.isLetter == true { s -= w.word.count <= 1 ? 1 : w.word.count <= 3 ? 0.4 : 0 }
            if verses { s += startsVerse(r[i]) ? 1.5 : startsVerse(r[starts[k - 1]]) ? -1 : 0 }
            s -= 0.5 * abs(Double(2 * k - n)) / Double(n)               // empate: perto do meio
            if s > best.score { best = (s, i, pause) }
        }
        guard n > 8 || best.score > 1.2 || best.pause > 1.2 else { return [r] }
        return phrases(Array(r[..<best.at])) + phrases(Array(r[best.at...]))
    }

    /// As palavras como foram ouvidas, sem pontuação nas pontas e com maiúscula no começo.
    private static func written(_ l: [Heard]) -> String? {
        let t = l.map(\.raw).filter { !$0.isEmpty }.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",.;: "))
        return t.first.map { $0.uppercased() + t.dropFirst() }
    }
    /// Linhas provisórias de um trecho recém-ouvido.
    static func draft(_ h: [Heard]) -> [String] {
        guard h.count >= 2, h.reduce(0, { $0 + $1.confidence }) / Double(h.count) >= sure else { return [] }
        return phrases(h).compactMap(written)
    }

    private func take(_ t: inout [Bool], from a: Double, to b: Double) { for i in heard.indices where heard[i].time >= a && heard[i].time <= b { t[i] = true } }

    /// O que foi cantado ou falado fora da letra original, em linhas curtas, como o reconhecedor entendeu.
    /// Palavra solta ou incerta fica de fora: ali o mais comum é ele ter ouvido errado.
    private func extras(_ taken: [Bool]) -> [Sung] {
        var runs: [[Heard]] = [], open = false
        for (i, h) in heard.enumerated() {
            if taken[i] { open = false; continue }
            if open, let l = runs.last?.last, h.time - l.time < 3 { runs[runs.count - 1].append(h) } else { runs.append([h]); open = true }
        }
        var out: [Sung] = []
        for r in runs where r.count >= 3 && r.filter({ $0.word.count > 2 }).count >= 2 && r.reduce(0, { $0 + $1.confidence }) / Double(r.count) >= Self.sure {
            let lines = Self.phrases(r)
            for l in lines {
                guard let t = Self.written(l) else { continue }
                out.append(Sung(line: -1, start: l[0].time, heard: true, end: l.last!.time, said: t))
            }
        }
        return out
    }
}
