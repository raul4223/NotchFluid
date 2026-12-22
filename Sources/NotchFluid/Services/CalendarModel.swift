import SwiftUI
import EventKit

struct CalEntry: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let color: Color
    var reminder = false
    var timeText: String {
        if allDay { return L("Dia inteiro") }
        let s = start.formatted(date: .omitted, time: .shortened)
        return reminder ? s : "\(s) – \(end.formatted(date: .omitted, time: .shortened))"
    }
}

/// Dados das visualizações do calendário (agenda, semana, mês). Lê direto do EventKit, no Mac.
final class CalendarModel: ObservableObject {
    static let shared = CalendarModel()
    @Published var selected = Calendar.current.startOfDay(for: Date())
    @Published private(set) var anchor = Calendar.current.startOfDay(for: Date())
    @Published private(set) var byDay: [Date: [CalEntry]] = [:]
    @Published private(set) var calendars: [(id: String, title: String, color: Color)] = []

    private var store: EKEventStore { CalendarService.shared.store }
    private let queue = DispatchQueue(label: "nf.calendar", qos: .userInitiated)
    private var token = 0
    private var today = Calendar.current.startOfDay(for: Date())
    var cal: Calendar { Calendar.current }

    private init() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in self?.load() }
        nc.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in self?.goToday() }
    }

    static let demo = CommandLine.arguments.contains("--demo-data")     // capturas de tela: eventos inventados

    func appear() {
        let t = cal.startOfDay(for: Date())
        if t != today { today = t; selected = t; anchor = t }
        load()
    }
    func select(_ d: Date) {
        selected = cal.startOfDay(for: d)
        if !cal.isDate(d, equalTo: anchor, toGranularity: .month) { anchor = selected; load() }
    }
    func goToday() { today = cal.startOfDay(for: Date()); selected = today; anchor = today; load() }
    func move(_ n: Int, _ unit: Calendar.Component) {
        guard let d = cal.date(byAdding: unit, value: n, to: unit == .month ? anchor : selected) else { return }
        if unit == .month {
            anchor = d
            selected = cal.isDate(today, equalTo: d, toGranularity: .month) ? today : (cal.dateInterval(of: .month, for: d)?.start ?? d)
        } else { selected = cal.startOfDay(for: d); anchor = selected }
        load()
    }
    /// Semanas (linhas de 7 dias) do mês em exibição.
    var weeks: [[Date]] {
        guard let m = cal.dateInterval(of: .month, for: anchor), let first = cal.dateInterval(of: .weekOfYear, for: m.start)?.start else { return [] }
        var out: [[Date]] = [], d = first
        while d < m.end { out.append((0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: d) }); d = cal.date(byAdding: .day, value: 7, to: d)! }
        return out
    }
    var week: [Date] {
        guard let s = cal.dateInterval(of: .weekOfYear, for: selected)?.start else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: s) }
    }
    func entries(_ d: Date) -> [CalEntry] { byDay[cal.startOfDay(for: d)] ?? [] }

    func load() {
        if Self.demo { byDay = demoData(); return }
        guard CalendarService.shared.authorized else { byDay = [:]; return }
        token += 1
        let t = token, hidden = Set(Prefs.shared.calHidden), wantReminders = Prefs.shared.calReminders
        // mês em exibição com folga, mais as próximas duas semanas (agenda e cartão do Recanto)
        let m = cal.dateInterval(of: .month, for: anchor)!
        let from = min(cal.date(byAdding: .day, value: -7, to: m.start)!, today)
        let to = max(cal.date(byAdding: .day, value: 14, to: m.end)!, cal.date(byAdding: .day, value: 15, to: today)!)
        queue.async {
            let all = self.store.calendars(for: .event)
            let show = all.filter { !hidden.contains($0.calendarIdentifier) }
            var map: [Date: [CalEntry]] = [:]
            // o EventKit só aceita janelas de até 4 anos; navegando muito longe, lê só o mês
            let near = to.timeIntervalSince(from) < 86_400 * 1000
            if !show.isEmpty {
                let pred = self.store.predicateForEvents(withStart: near ? from : m.start, end: near ? to : m.end, calendars: show)
                for e in self.store.events(matching: pred) {
                    let c = CalEntry(id: (e.eventIdentifier ?? UUID().uuidString) + "\(e.startDate.timeIntervalSince1970)", title: e.title ?? L("Sem título"),
                                     start: e.startDate, end: e.endDate, allDay: e.isAllDay, color: Color(cgColor: e.calendar.cgColor))
                    var d = self.cal.startOfDay(for: max(e.startDate, from))
                    let last = min(e.endDate, to)
                    repeat { map[d, default: []].append(c); d = self.cal.date(byAdding: .day, value: 1, to: d)! } while d < last
                }
            }
            let cals = all.map { ($0.calendarIdentifier, $0.title, Color(cgColor: $0.cgColor)) }.sorted { $0.1 < $1.1 }
            func publish(_ extra: [CalEntry]) {
                var m = map
                for r in extra { m[self.cal.startOfDay(for: r.start), default: []].append(r) }
                for k in m.keys { m[k]!.sort { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) } }
                DispatchQueue.main.async {
                    guard t == self.token else { return }
                    self.calendars = cals.map { (id: $0.0, title: $0.1, color: $0.2) }
                    if m != self.byDay { withAnimation(Anim.tab) { self.byDay = m } }
                }
            }
            guard wantReminders, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { publish([]); return }
            let rp = self.store.predicateForIncompleteReminders(withDueDateStarting: from, ending: to, calendars: nil)
            self.store.fetchReminders(matching: rp) { rs in
                publish((rs ?? []).compactMap { r in
                    guard let c = r.dueDateComponents, let d = self.cal.date(from: c) else { return nil }
                    return CalEntry(id: r.calendarItemIdentifier, title: r.title ?? L("Lembrete"), start: d, end: d,
                                    allDay: c.hour == nil, color: Color(cgColor: r.calendar.cgColor), reminder: true)
                })
            }
        }
    }

    func complete(_ e: CalEntry) {
        guard e.reminder, let r = store.calendarItem(withIdentifier: e.id) as? EKReminder else { return }
        r.isCompleted = true
        try? store.save(r, commit: true)
        Haptics.tap(); load()
    }
    func requestReminders(_ done: @escaping (Bool) -> Void) {
        store.requestFullAccessToReminders { ok, _ in DispatchQueue.main.async { done(ok); self.load() } }
    }
    /// Cria um evento no calendário padrão. Devolve a mensagem de erro, se houver.
    func create(title: String, start: Date, minutes: Int?) -> String? {
        guard let c = store.defaultCalendarForNewEvents else { return L("Nenhum calendário aceita novos eventos.") }
        let e = EKEvent(eventStore: store)
        e.title = title; e.calendar = c
        if let minutes { e.startDate = start; e.endDate = start.addingTimeInterval(Double(minutes) * 60) }
        else { e.isAllDay = true; e.startDate = cal.startOfDay(for: start); e.endDate = e.startDate }
        do { try store.save(e, span: .thisEvent, commit: true) } catch { return error.localizedDescription }
        CalendarService.shared.refresh(); load()
        return nil
    }
    func openCalendarApp() {
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.openApplication(at: u, configuration: .init()) }
    }

    private func demoData() -> [Date: [CalEntry]] {
        func e(_ day: Int, _ t: String, _ h: Double, _ len: Double, _ c: Color, _ r: Bool = false) -> (Date, CalEntry) {
            let d = cal.date(byAdding: .day, value: day, to: today)!
            let s = d.addingTimeInterval(h * 3600)
            return (d, CalEntry(id: "\(day)\(t)", title: t, start: s, end: s.addingTimeInterval(len * 3600), allDay: false, color: c, reminder: r))
        }
        let v = Color(red: 0.55, green: 0.5, blue: 1), b = Color(red: 0.2, green: 0.62, blue: 1), o = Color(red: 1, green: 0.66, blue: 0.2), g = Color(red: 0.3, green: 0.85, blue: 0.5)
        let l = [e(0, L("Reunião de design"), 15, 0.75, v), e(0, L("Revisão do lançamento"), 16, 1, b), e(0, L("Enviar proposta"), 17.5, 0, o, true), e(0, L("Jantar com a Ana"), 19, 1.5, o),
                 e(1, L("Academia"), 7, 1, g), e(1, L("Dentista"), 14, 1, b), e(2, L("Almoço em família"), 12.5, 2, o), e(3, L("Voo para Recife"), 9, 3, v), e(-2, L("Planejamento"), 10, 1, g), e(6, L("Aniversário do João"), 18, 3, o), e(8, L("Retro do time"), 15, 1, v)]
        return Dictionary(grouping: l, by: \.0).mapValues { $0.map(\.1).sorted { $0.start < $1.start } }
    }
}
