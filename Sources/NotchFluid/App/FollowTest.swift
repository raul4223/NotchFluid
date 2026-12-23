import AppKit

/// Testes da letra que acompanha a música, sem abrir o app:
/// `--test-aligner eventos letra saída`: refaz o alinhamento com palavras já ouvidas ("F palavra@tempo …" por linha).
/// `--test-follow bundle letra idioma duração saída`: ouve de verdade um app que comece a tocar agora (mudo para quem está perto).
enum FollowTest {
    static func runIfAsked() {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--test-aligner"), i + 3 < a.count { align(a[i + 1], a[i + 2], a[i + 3]) }
        if let i = a.firstIndex(of: "--test-follow"), i + 5 < a.count { follow(a[i + 1], a[i + 2], a[i + 3], Double(a[i + 4]) ?? 30, a[i + 5]) }
    }
    private static func lines(_ f: String) -> [String] { ((try? String(contentsOfFile: f, encoding: .utf8)) ?? "").components(separatedBy: "\n") }

    private static func align(_ events: String, _ lyrics: String, _ out: String) -> Never {
        var al = LyricAligner(lines: lines(lyrics)); let t0 = Date(); var live = 0
        for l in lines(events) where l.count > 2 {
            let hs = l.dropFirst(2).split(separator: " ").compactMap { w -> LyricAligner.Heard? in
                let p = w.split(separator: "@"); return p.count == 2 ? .init(word: String(p[0]), time: Double(p[1])!) : nil }
            if l.hasPrefix("F") { al.add(hs) } else { _ = al.line(with: hs); live += 1 }
        }
        report(al.timeline(), "alinhamento em \(String(format: "%.2f", Date().timeIntervalSince(t0))) s, \(live) consultas ao vivo", out)
    }
    private static func follow(_ bundle: String, _ lyrics: String, _ lang: String, _ duration: Double, _ out: String) -> Never {
        let ls = lines(lyrics), t0 = Date(); var log = ""
        let s = FollowSession(key: TrackKey(title: "teste", artist: "", album: "", duration: duration), lines: ls, locale: Locale(identifier: lang), bundle: bundle, mute: true) { _, i in
            log += String(format: "vivo %.2f %d\n", Date().timeIntervalSince(t0), i ?? -1)
        }
        s.anchor(0, playing: true)
        let t = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in s.keepAlive() }
        RunLoop.main.run(until: t0.addingTimeInterval(duration)); t.invalidate()
        s.finish { r, heard in
            log += "ouviu \(heard), guardaria \(r != nil)\n" + (r ?? []).map { String(format: "%.2f %@", $0.time ?? 0, $0.text) }.joined(separator: "\n") + "\n"
            try? log.write(toFile: out, atomically: true, encoding: .utf8); exit(0)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(20)); try? (log + "não terminou\n").write(toFile: out, atomically: true, encoding: .utf8); exit(1)
    }
    private static func report(_ t: LyricAligner.Timeline, _ head: String, _ out: String) -> Never {
        let s = "\(head)\nmarcadas \(t.marked)/\(t.total), maior trecho estimado \(Int(t.longestGap)) s, confiável \(t.reliable)\n"
            + t.starts.sorted { $0.key < $1.key }.map { String(format: "%d %.2f", $0.key, $0.value) }.joined(separator: "\n") + "\n"
        try? s.write(toFile: out, atomically: true, encoding: .utf8); exit(0)
    }
}
