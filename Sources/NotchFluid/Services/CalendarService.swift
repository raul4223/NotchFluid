import Foundation
import EventKit

final class CalendarService: ObservableObject {
    static let shared = CalendarService()
    @Published private(set) var nextTitle: String?
    @Published private(set) var nextStart: Date?
    @Published private(set) var minutesUntil: Int?       // preenchido só quando faltam <= 10 min
    @Published private(set) var authorized = false

    private let store = EKEventStore()
    private var timer: Timer?
    private var requested = false

    func start() {
        guard timer == nil else { return }
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { authorized = true }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refresh()
    }

    /// Pede acesso na primeira vez em que o widget aparece.
    func requestIfNeeded() {
        guard !requested else { return }
        requested = true
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { authorized = true; refresh(); return }
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else { return }
        store.requestFullAccessToEvents { [weak self] ok, _ in
            DispatchQueue.main.async { self?.authorized = ok; self?.refresh() }
        }
    }

    func refresh() {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            authorized = false; nextTitle = nil; nextStart = nil; minutesUntil = nil; return
        }
        authorized = true
        let now = Date()
        let end = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400)
        let pred = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let next = store.events(matching: pred)
            .filter { !$0.isAllDay && $0.startDate > now }
            .sorted { $0.startDate < $1.startDate }
            .first
        nextTitle = next?.title
        nextStart = next?.startDate
        if let s = next?.startDate {
            let mins = Int(ceil(s.timeIntervalSinceNow / 60))
            minutesUntil = mins <= 10 ? max(mins, 1) : nil
        } else { minutesUntil = nil }
    }

    /// Eventos de agora até o fim do dia (para o módulo Calendário).
    func todayEvents() -> [EKEvent] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let pred = store.predicateForEvents(withStart: start, end: start.addingTimeInterval(86_400), calendars: nil)
        return store.events(matching: pred)
            .filter { $0.isAllDay || $0.endDate > now }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
    }

    var nextLine: String? {
        guard let t = nextTitle, let s = nextStart else { return nil }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return "Próximo: \(t) \(f.string(from: s))"
    }
}
