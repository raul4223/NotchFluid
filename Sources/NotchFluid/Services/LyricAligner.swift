import Foundation

/// Casa palavras ouvidas (com o tempo de cada uma) com a letra escrita. Um alinhamento só serve para os dois usos:
/// a linha de agora, enquanto a música toca, e o começo de cada linha, no fim. Pular uma palavra da letra ou do que foi
/// ouvido custa pontos; é isso que evita confundir um refrão com a repetição seguinte. Depois de um silêncio, pular
/// letra custa menos. Pesos escolhidos com quatro músicas de estilos diferentes.
struct LyricAligner {
    struct Heard { let word: String; let time: Double }
    private struct Word { let id: Int; let line: Int }

    private static let skipLyric: Float = 0.2, skipHeard: Float = 0.5
    private let words: [Word], vocab: [[Character]], firstWord: [Int: Int]
    private var score: [Float]
    private var steps: [[UInt8]] = []          // 0 = ignora a ouvida, 1 = casou, 2 = pula palavra da letra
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
        self.words = words; self.vocab = vocab; firstWord = first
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
            score = next(score, after: heard.last?.time ?? 0, w, &s)
            steps.append(s); heard.append(w)
        }
    }

    /// Linha que está sendo cantada, contando também as palavras ainda provisórias.
    mutating func line(with pending: [Heard]) -> Int? {
        var r = score, t = heard.last?.time ?? 0, s = [UInt8](repeating: 0, count: words.count + 1)
        for w in pending { r = next(r, after: t, w, &s); t = w.time }
        let j = best(r)
        return j > 0 ? words[j - 1].line : nil
    }

    private func best(_ r: [Float]) -> Int { r.indices.max { r[$0] < r[$1] } ?? 0 }

    private mutating func next(_ prev: [Float], after last: Double, _ h: Heard, _ step: inout [UInt8]) -> [Float] {
        let gap = Float(max(0, h.time - last)), skip = Self.skipLyric * (gap > 1.5 ? 1.5 / gap : 1)
        let weight: Float = h.word.count <= 2 ? 0.3 : 1, drop = Self.skipHeard * weight
        let sim = similarity(h.word)
        var out = prev
        out[0] = prev[0] - drop; step[0] = 0
        for j in 1..<max(prev.count, 1) {
            var v = prev[j] - drop, k: UInt8 = 0
            let q = sim[words[j - 1].id]
            if q > 0, prev[j - 1] + q * weight >= v { v = prev[j - 1] + q * weight; k = 1 }
            if out[j - 1] - skip > v { v = out[j - 1] - skip; k = 2 }
            out[j] = v; step[j] = k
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

    struct Timeline {
        let starts: [Int: Double]        // começo de cada linha com palavras
        let marked: Int, total: Int      // linhas ouvidas de fato (as outras são estimadas entre as vizinhas)
        let longestGap: Double           // maior trecho seguido só de estimativa (s)
        /// Só vale guardar o que dá para confiar: quase todas as linhas ouvidas, ou menos, desde que as estimadas
        /// fiquem presas entre vizinhas bem próximas (letras rápidas, de linhas curtas).
        var reliable: Bool {
            guard total >= 6 else { return false }
            let part = Double(marked) / Double(total)
            return (part >= 0.75 && longestGap <= 25) || (part >= 0.55 && longestGap <= 6)
        }
    }

    func timeline() -> Timeline {
        var at: [Int: Double] = [:], i = heard.count, j = best(score)
        while i > 0, j > 0 {
            switch steps[i - 1][j] {
            case 1: at[j - 1] = heard[i - 1].time; i -= 1; j -= 1
            case 2: j -= 1
            default: i -= 1
            }
        }
        let ks = at.keys.sorted()
        let rates = zip(ks, ks.dropFirst()).filter { $1 - $0 <= 2 }.map { (at[$1]! - at[$0]!) / Double($1 - $0) }.filter { $0 > 0.05 && $0 < 2 }.sorted()
        let pace = rates.isEmpty ? 0.4 : rates[rates.count / 2]

        var real: [Int: Double] = [:]
        for (l, f) in firstWord {
            let c = (f..<min(f + 4, words.count)).filter { words[$0].line == l }.compactMap { k in at[k].map { $0 - Double(k - f) * pace } }
            // o reconhecedor às vezes estica a primeira palavra para dentro da pausa anterior: a segunda corrige
            if let a = c.first { real[l] = c.count > 1 ? max(a, c[1] - 0.3) : a }
        }
        let known = real.keys.sorted()
        var all = real, gap = 0.0
        for l in firstWord.keys where real[l] == nil {
            let a = known.last { $0 < l }, b = known.first { $0 > l }, f = Double(firstWord[l]!)
            if let a, let b {
                let fa = Double(firstWord[a]!), fb = Double(firstWord[b]!)
                all[l] = real[a]! + (real[b]! - real[a]!) * (f - fa) / (fb - fa)
                gap = max(gap, real[b]! - real[a]!)
            } else if let a { all[l] = real[a]! + (f - Double(firstWord[a]!)) * pace
            } else if let b { all[l] = max(0, real[b]! - (Double(firstWord[b]!) - f) * pace) }
        }
        var last = 0.0
        for l in all.keys.sorted() { last = max(last, all[l]!); all[l] = last }      // nunca volta no tempo
        return Timeline(starts: all, marked: real.count, total: firstWord.count, longestGap: gap)
    }
}
