import SwiftUI
import EventKit

private let calRed = Color(red: 1, green: 0.33, blue: 0.33)

/// Módulo Calendário: agenda, semana ou mês (a escolha fica guardada).
struct CalendarModule: View {
    @ObservedObject var svc = CalendarService.shared
    @ObservedObject var m = CalendarModel.shared
    @ObservedObject var prefs = Prefs.shared
    @LState private var adding = false

    var body: some View {
        VStack(spacing: 8) {
            header
            if !svc.authorized && !CalendarModel.demo { CalendarPermission() }
            else if adding { NewEventForm { withAnimation(Anim.tab) { adding = false } } }
            else {
                switch prefs.calStyle {
                case .month:
                    HStack(spacing: 18) { DayList(day: m.selected).frame(maxWidth: .infinity); MonthGrid().frame(width: 330) }
                case .week: WeekView()
                case .agenda: AgendaView()
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .widgetCard(glow: true)
        .onAppear { svc.requestIfNeeded(); m.appear() }
        .onChange(of: svc.authorized) { _, _ in m.load() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            DayTitle(day: m.selected)
            icon("plus", L("Novo evento")) { withAnimation(Anim.tab) { adding.toggle() } }
            icon("arrow.up.forward.app", L("Abrir o Calendário")) { m.openCalendarApp() }
            if !Calendar.current.isDateInToday(m.selected) {
                Button(L("Hoje")) { withAnimation(Anim.tab) { m.goToday() } }.buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(calRed)
            }
            Spacer()
            HStack(spacing: 0) {
                ForEach(CalendarStyle.allCases) { s in
                    let on = prefs.calStyle == s
                    Button { withAnimation(Anim.tab) { prefs.calStyle = s; adding = false } } label: {
                        Text(s.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? .white : .white.opacity(0.55))
                            .padding(.horizontal, 10).frame(height: 21)
                            .background { if on { Capsule().fill(.white.opacity(0.17)) } }.contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2).background(Capsule().fill(.white.opacity(0.07)))
            icon("chevron.left", L("Anterior")) { step(-1) }
            Text(m.anchor.formatted(.dateTime.month(.abbreviated)).replacingOccurrences(of: ".", with: "") + " " + m.anchor.formatted(.dateTime.year())).textCase(.uppercase)
                .font(.system(size: 12, weight: .bold)).foregroundStyle(calRed).frame(width: 84)
            icon("chevron.right", L("Próximo")) { step(1) }
        }
        .frame(height: 25)
    }
    private func step(_ n: Int) { withAnimation(Anim.tab) { prefs.calStyle == .month ? m.move(n, .month) : m.move(n * 7, .day) } }
    private func icon(_ n: String, _ h: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Image(systemName: n).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.85)).frame(width: 22, height: 22)
                .background(Circle().fill(.white.opacity(0.1))).contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle()).help(h).accessibilityLabel(h)
    }
}

private struct DayTitle: View {
    let day: Date
    var size: CGFloat = 13
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        HStack(spacing: 5) {
            Text(day.formatted(.dateTime.weekday(.abbreviated))).textCase(.uppercase).foregroundStyle(calRed)
            Text(day.formatted(.dateTime.day())).foregroundStyle(.white)
            if prefs.calWeekNumber { Text(L("S\(Calendar.current.component(.weekOfYear, from: day))")).foregroundStyle(calRed.opacity(0.55)) }
        }
        .font(.system(size: size, weight: .bold)).lineLimit(1).fixedSize()
    }
}

struct CalendarPermission: View {
    var body: some View {
        VStack(spacing: 8) {
            Text(L("Permita o acesso ao Calendário para ver seus eventos aqui.")).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center)
            GlassCapsuleButton {
                if EKEventStore.authorizationStatus(for: .event) == .notDetermined { CalendarService.shared.requestIfNeeded(force: true) }
                else { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) }
            } label: { Text(L("Permitir")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 6) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Evento em cartão colorido; lembrete com o círculo para concluir.
struct EntryRow: View {
    let entry: CalEntry
    var compact = false
    var body: some View {
        let past = entry.end < Date() && !entry.allDay && !entry.reminder
        HStack(spacing: 8) {
            if entry.reminder {
                Button { CalendarModel.shared.complete(entry) } label: { Circle().strokeBorder(entry.color, lineWidth: 2).frame(width: 15, height: 15).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(L("Concluir lembrete"))
                Text(entry.title).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 4)
                if !entry.allDay { Text(entry.timeText).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)) }
            } else {
                Capsule().fill(entry.color).frame(width: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.title).foregroundStyle(.white).lineLimit(1)
                    if !compact { Text(entry.timeText).font(.system(size: 10.5, weight: .medium)).foregroundStyle(entry.color.mix(with: .white, by: 0.35)).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 7).padding(.vertical, 4)
        .frame(height: entry.reminder || compact ? 25 : 36)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(entry.reminder ? .white.opacity(0.09) : entry.color.opacity(0.2)))
        .opacity(past ? 0.5 : 1)
        .help("\(entry.title) · \(entry.timeText)")
    }
}

struct DayList: View {
    let day: Date
    @ObservedObject private var m = CalendarModel.shared
    var body: some View {
        let es = m.entries(day)
        if es.isEmpty {
            Text(Calendar.current.isDateInToday(day) ? L("Nada marcado para hoje") : L("Nada marcado neste dia"))
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView { VStack(spacing: 5) { ForEach(es) { EntryRow(entry: $0) } } }.scrollIndicators(.never)
        }
    }
}

struct MonthGrid: View {
    var small = false
    @ObservedObject private var m = CalendarModel.shared
    var body: some View {
        let weeks = m.weeks, cal = Calendar.current
        let sy = cal.veryShortStandaloneWeekdaySymbols, first = cal.firstWeekday - 1
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    let d = (first + i) % 7
                    Text(sy[d]).foregroundStyle(.white.opacity(d == 0 || d == 6 ? 0.35 : 0.6)).frame(maxWidth: .infinity)
                }
            }
            .font(.system(size: small ? 9 : 10.5, weight: .bold)).frame(height: small ? 13 : 16)
            ForEach(weeks, id: \.first) { w in
                HStack(spacing: 0) { ForEach(w, id: \.self) { d in cell(d, cal) } }.frame(maxHeight: .infinity)
            }
        }
    }
    private func cell(_ d: Date, _ cal: Calendar) -> some View {
        let today = cal.isDateInToday(d), sel = d == m.selected
        let inMonth = cal.isDate(d, equalTo: m.anchor, toGranularity: .month)
        let has = m.entries(d)
        return Button { withAnimation(Anim.peek) { m.select(d) } } label: {
            Text("\(cal.component(.day, from: d))").font(.system(size: small ? 10.5 : 12, weight: .semibold)).monospacedDigit()
                .foregroundStyle(.white.opacity(today || sel ? 1 : (inMonth ? (cal.isDateInWeekend(d) ? 0.5 : 0.95) : 0.2)))
                .frame(width: small ? 18 : 24, height: small ? 17 : 22)
                .background { if today { Capsule().fill(calRed) } else if sel { Capsule().fill(.white.opacity(0.2)) } }
                .overlay(alignment: .bottom) {
                    if !has.isEmpty && !today && !small && inMonth {
                        HStack(spacing: 2) { ForEach(has.prefix(3)) { Circle().fill($0.color).frame(width: 3, height: 3) } }.offset(y: 1.5)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.formatted(date: .complete, time: .omitted)).accessibilityValue(has.isEmpty ? "" : L("\(has.count) eventos"))
    }
}

private struct WeekView: View {
    @ObservedObject private var m = CalendarModel.shared
    var body: some View {
        HStack(spacing: 6) {
            ForEach(m.week, id: \.self) { d in
                let today = Calendar.current.isDateInToday(d), es = m.entries(d)
                VStack(spacing: 5) {
                    HStack(spacing: 4) {
                        Text(d.formatted(.dateTime.weekday(.abbreviated))).textCase(.uppercase).foregroundStyle(today ? calRed : .white.opacity(0.5))
                        Text(d.formatted(.dateTime.day())).foregroundStyle(.white)
                    }
                    .font(.system(size: 11, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                    ScrollView {
                        VStack(spacing: 3) {
                            ForEach(es) { e in
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(e.title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                                    if !e.allDay { Text(e.start.formatted(date: .omitted, time: .shortened)).font(.system(size: 9)).foregroundStyle(.white.opacity(0.6)) }
                                }
                                .padding(.horizontal, 6).padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(e.color.opacity(0.3))).help("\(e.title) · \(e.timeText)")
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
                .padding(6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(today ? 0.1 : 0.04)))
            }
        }
    }
}

private struct AgendaView: View {
    @ObservedObject private var m = CalendarModel.shared
    var body: some View {
        let cal = Calendar.current
        let days = (0..<14).compactMap { cal.date(byAdding: .day, value: $0, to: m.selected) }.filter { !m.entries($0).isEmpty }
        if days.isEmpty {
            Text(L("Nada nas próximas duas semanas")).font(.system(size: 12)).foregroundStyle(.white.opacity(0.55)).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(days, id: \.self) { d in
                        HStack(alignment: .top, spacing: 14) {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(cal.isDateInToday(d) ? L("Hoje") : (cal.isDateInTomorrow(d) ? L("Amanhã") : d.formatted(.dateTime.weekday(.wide)).capitalized))
                                    .font(.system(size: 12, weight: .bold)).foregroundStyle(cal.isDateInToday(d) ? calRed : .white)
                                Text(d.formatted(.dateTime.day().month(.abbreviated))).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                            }
                            .frame(width: 92, alignment: .trailing).padding(.top, 3)
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 5) {
                                ForEach(m.entries(d)) { EntryRow(entry: $0) }
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }
}

private struct NewEventForm: View {
    let done: () -> Void
    @EnvironmentObject private var vm: NotchViewModel
    @LState private var title = ""
    @LState private var time = Date()
    @LState private var minutes = 60
    @LState private var error: String?
    @FocusState private var focus: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(L("Título do evento"), text: $title).textFieldStyle(.plain).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .focused($focus).padding(.horizontal, 14).frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.1))).onSubmit(save).onExitCommand(perform: done)
            HStack(spacing: 12) {
                Text(CalendarModel.shared.selected.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                if minutes > 0 { DatePicker("", selection: $time, displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.field) }
                Picker("", selection: $minutes) {
                    Text("15 min").tag(15); Text("30 min").tag(30); Text("45 min").tag(45); Text(L("1 hora")).tag(60); Text(L("2 horas")).tag(120); Text(L("Dia inteiro")).tag(0)
                }
                .labelsHidden().frame(width: 120)
                Spacer()
                GlassCapsuleButton(action: done) { Text(L("Cancelar")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).padding(.horizontal, 14).padding(.vertical, 6) }
                GlassCapsuleButton(tint: calRed.opacity(0.75), action: save) { Text(L("Adicionar")).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 6) }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(calRed) }
            Spacer(minLength: 0)
        }
        .padding(.top, 8).environment(\.colorScheme, .dark)
        .onAppear {
            let c = Calendar.current
            time = c.date(bySetting: .minute, value: 0, of: Date()) ?? Date()
            vm.notesFocused = true               // digitando: o notch não fecha ao tirar o mouse
            NSApp.windows.first { $0 is NotchPanel }?.makeKey()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focus = true }
        }
        .onDisappear { vm.notesFocused = false }
    }
    private func save() {
        let t = title.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }
        let c = Calendar.current, h = c.dateComponents([.hour, .minute], from: time)
        let start = c.date(bySettingHour: h.hour ?? 9, minute: h.minute ?? 0, second: 0, of: CalendarModel.shared.selected) ?? time
        if let e = CalendarModel.shared.create(title: t, start: start, minutes: minutes > 0 ? minutes : nil) { error = e } else { done() }
    }
}

/// Cartão do Recanto: estreito = eventos de hoje; largo = eventos + mês.
struct HomeCalendarCard: View {
    @ObservedObject var svc = CalendarService.shared
    @ObservedObject var m = CalendarModel.shared
    @Environment(\.nfPreview) private var preview
    var body: some View {
        GeometryReader { g in
            let wide = g.size.width >= 320
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    DayTitle(day: m.selected, size: 12)
                    if !svc.authorized && !CalendarModel.demo { CalendarPermission() } else { DayList(day: m.selected) }
                }
                .frame(maxWidth: .infinity)
                if wide { MonthGrid(small: true).frame(width: min(180, g.size.width * 0.48)) }
            }
        }
        .padding(12)
        .onAppear { if !preview { svc.requestIfNeeded() }; m.appear() }
        .onChange(of: svc.authorized) { _, _ in m.load() }
    }
}
