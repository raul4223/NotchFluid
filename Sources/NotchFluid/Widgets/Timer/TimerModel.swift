import AppKit
import UserNotifications

extension Notification.Name { static let timerDidFinish = Notification.Name("timerDidFinish") }

/// Timer único (singleton) para continuar rodando com o notch fechado.
final class TimerModel: ObservableObject {
    static let shared = TimerModel()
    static let maxSeconds = 99 * 3600 + 59 * 60 + 59

    @Published private(set) var remaining: Int = 0      // segundos exibidos
    @Published private(set) var isRunning = false
    /// Duração total da contagem atual (para a barra de progresso); 0 = parado.
    @Published private(set) var total: Int = 0
    private var endDate: Date?
    private var ticker: Timer?
    private var askedPermission = false

    var hours: Int { remaining / 3600 }
    var minutes: Int { (remaining % 3600) / 60 }
    var seconds: Int { remaining % 60 }

    /// componente: 0 = horas, 1 = minutos, 2 = segundos
    func adjust(component: Int, by delta: Int) {
        let unit = [3600, 60, 1][component]
        set(remaining + delta * unit)
    }
    func add(_ secs: Int) { set(remaining + secs) }

    private func set(_ value: Int) {
        remaining = min(max(0, value), Self.maxSeconds)
        if isRunning {
            if remaining == 0 { stopTicker() } else { endDate = Date().addingTimeInterval(TimeInterval(remaining)) }
        }
        if total > 0 { total = max(total, remaining) }
    }

    func toggle() {
        if isRunning { pause() } else { start() }
    }

    func start() {
        guard remaining > 0 else { return }
        requestNotificationPermissionIfNeeded()
        endDate = Date().addingTimeInterval(TimeInterval(remaining))
        if total == 0 || remaining > total { total = remaining }
        isRunning = true
        ticker?.invalidate()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    func pause() {
        if let e = endDate { remaining = max(0, Int(ceil(e.timeIntervalSinceNow))) }
        stopTicker()
    }

    func reset() {
        stopTicker()
        remaining = 0
        total = 0
    }

    private func stopTicker() {
        ticker?.invalidate(); ticker = nil
        endDate = nil
        isRunning = false
    }

    private func tick() {
        guard let e = endDate else { return }
        let left = max(0, Int(ceil(e.timeIntervalSinceNow)))
        if left != remaining { remaining = left }
        if left == 0 { finish() }
    }

    /// Horário em que a contagem termina (só com ela rodando).
    var endsAt: Date? { endDate }

    private func finish() {
        stopTicker()
        total = 0
        NSSound(named: "Glass")?.play()
        notify()
        NotificationLog.shared.add(icon: "timer", color: "FF9933", title: L("Timer concluído"), subtitle: L("O tempo acabou."))
        NotificationCenter.default.post(name: .timerDidFinish, object: nil)
    }

    private func requestNotificationPermissionIfNeeded() {
        guard !askedPermission else { return }
        askedPermission = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notify() {
        let c = UNMutableNotificationContent()
        c.title = L("Timer concluído")
        c.body = L("O tempo acabou.")
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    static func format(_ s: Int) -> String {
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }
}
