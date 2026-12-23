import AppKit

/// Testes da letra que acompanha a música, sem abrir o app:
/// `--test-aligner eventos letra saída`: refaz o alinhamento com palavras já ouvidas ("F palavra@tempo …" por linha).
/// `--test-discard S`: aos S segundos apaga a letra feita pelo app e 5 s depois libera criar de novo; `--test-asking` abre a pergunta.
/// `--test-follow bundle letra idioma duração saída`: ouve de verdade um app que comece a tocar agora (mudo para quem está perto).
enum FollowTest {
    static func runIfAsked() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--test-discard"), i + 1 < a.count, let t = Double(a[i + 1]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { LyricsService.shared.discardOwn() }
            DispatchQueue.main.asyncAfter(deadline: .now() + t + 5) { LyricsService.shared.allowOwn() }
        }
        if let i = a.firstIndex(of: "--test-aligner"), i + 3 < a.count { align(a[i + 1], a[i + 2], a[i + 3]) }
        if let i = a.firstIndex(of: "--test-follow"), i + 5 < a.count { follow(a[i + 1], a[i + 2], a[i + 3], Double(a[i + 4]) ?? 30, a[i + 5]) }
    }
    private static func lines(_ f: String) -> [String] { ((try? String(contentsOfFile: f, encoding: .utf8)) ?? "").components(separatedBy: "\n") }

    private static func align(_ events: String, _ lyrics: String, _ out: String) -> Never {
        var al = LyricAligner(lines: lines(lyrics)); let t0 = Date()
        for l in lines(events) where l.count > 2 {
            let hs = l.dropFirst(2).split(separator: " ").compactMap { w -> LyricAligner.Heard? in
                let p = w.split(separator: "@", omittingEmptySubsequences: false).map(String.init)
                return p.count < 2 ? nil : .init(word: p[0], time: Double(p[1])!, raw: p.count > 3 ? p[3] : p[0], confidence: p.count > 2 ? Double(p[2])! : 1) }
            if l.hasPrefix("F") { al.add(hs) }
        }
        report(al.timeline(), "alinhamento em \(String(format: "%.2f", Date().timeIntervalSince(t0))) s", out)
    }
    private static func follow(_ bundle: String, _ lyrics: String, _ lang: String, _ duration: Double, _ out: String) -> Never {
        let ls = lines(lyrics).allSatisfy(\.isEmpty) ? [] : lines(lyrics), t0 = Date(); var log = ""
        let s = FollowSession(key: TrackKey(title: "teste", artist: "", album: "", duration: duration), lines: ls, locale: Locale(identifier: lang), bundle: bundle, mute: true)
        s.anchor(0, playing: true)
        let t = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in s.keepAlive() }
        RunLoop.main.run(until: t0.addingTimeInterval(duration)); t.invalidate()
        s.finish(until: duration, whole: true, resumed: false) { sung, heard in
            let r = sung?.map { $0.line(ls) }
            log += "ouviu \(heard), guardaria \(r != nil)\n" + (r ?? []).map { String(format: "%.2f %@%@", $0.time ?? 0, $0.guessed ? "~" : "", $0.text) }.joined(separator: "\n") + "\n"
            try? log.write(toFile: out, atomically: true, encoding: .utf8); exit(0)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(20)); try? (log + "não terminou\n").write(toFile: out, atomically: true, encoding: .utf8); exit(1)
    }
    private static func report(_ t: LyricAligner.Timeline, _ head: String, _ out: String) -> Never {
        let s = String(format: "%@\nlinhas %d, palavras %.2f, conhecido %.2f, coberto %.2f, confiável %@\n", head, t.lines, t.words, t.known, t.covered, "\(t.reliable)")
            + t.sung.map { String(format: "%d %.2f %d %@\n", $0.line, $0.start, $0.heard ? 1 : 0, $0.said ?? "") }.joined()
        try? s.write(toFile: out, atomically: true, encoding: .utf8); exit(0)
    }
}
