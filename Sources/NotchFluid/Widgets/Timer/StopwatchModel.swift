import Foundation

/// Cronômetro único (continua contando com o notch fechado), com voltas como no Relógio da Apple.
final class StopwatchModel: ObservableObject {
    static let shared = StopwatchModel()

    @Published private(set) var isRunning = false
    @Published private(set) var laps: [TimeInterval] = []     // duração de cada volta, mais recente primeiro
    private var startedAt: Date?
    private var accumulated: TimeInterval = 0
    private var lapStart: TimeInterval = 0

    var elapsed: TimeInterval {
        accumulated + (startedAt.map { Date().timeIntervalSince($0) } ?? 0)
    }
    var hasTime: Bool { isRunning || accumulated > 0 }

    func toggle() { isRunning ? pause() : start() }

    func start() {
        guard !isRunning else { return }
        startedAt = Date()
        isRunning = true
    }

    func pause() {
        guard isRunning else { return }
        accumulated = elapsed
        startedAt = nil
        isRunning = false
    }

    func lap() {
        let now = elapsed
        laps.insert(now - lapStart, at: 0)
        lapStart = now
        if laps.count > 50 { laps.removeLast() }
    }

    func reset() {
        startedAt = nil; accumulated = 0; lapStart = 0
        laps = []; isRunning = false
    }

    /// "01:23,45" ou "1:01:23,45"
    static func format(_ t: TimeInterval, centis: Bool = true) -> String {
        let total = max(0, t)
        let cs = Int((total * 100).rounded(.down)) % 100
        let s = Int(total) % 60, m = (Int(total) / 60) % 60, h = Int(total) / 3600
        let base = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        return centis ? base + String(format: ",%02d", cs) : base
    }
}
