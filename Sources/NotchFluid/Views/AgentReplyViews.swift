import SwiftUI

func agentClock(_ t: TimeInterval) -> String {
    let s = max(0, Int(t)), h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

/// Linha de uma sessão. Passar o mouse mostra "Responder"; clicar abre o campo na própria linha.
struct AgentRow: View {
    let session: AgentSession
    var finish: AgentFinish? = nil              // nil = ainda rodando
    var compact = false
    @EnvironmentObject private var vm: NotchViewModel
    @ObservedObject private var bridge = AgentBridge.shared
    @Environment(\.nfPreview) private var preview
    @LState private var hovering = false
    @LState private var status: String?
    @FocusState private var focus: Bool

    private var running: Bool { finish == nil }
    private var open: Bool { bridge.composing == session.id && !preview }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: compact ? 8 : 10) {
                AgentLogo(kind: session.kind, size: compact ? (running ? 18 : 15) : 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.kind.displayName).font(.system(size: compact ? 12 : 13, weight: .semibold)).foregroundStyle(.white.opacity(running ? 1 : 0.8))
                    if let s = subtitle { Text(s).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)) }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                if hovering && !open {
                    Button(action: start) {
                        Label(L("Responder"), systemImage: "arrowshape.turn.up.left.fill").labelStyle(.titleAndIcon)
                            .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 9).frame(height: 22)
                            .background(Capsule().fill(session.kind.color.opacity(0.6))).contentShape(Capsule()).fixedSize()
                    }
                    .buttonStyle(PressScaleStyle()).help(L("Responder ao \(session.kind.displayName)")).transition(.opacity)
                } else if let f = finish {
                    Text(agentClock(f.duration)).font(.system(size: 10.5, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.45))
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { c in
                        Text(agentClock(c.date.timeIntervalSince(session.startedAt)))
                            .font(.system(size: compact ? 13 : 15, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(session.kind.color)
                    }
                }
            }
            .frame(height: 24)
            if open { field.transition(.opacity) }
        }
        .padding(.horizontal, compact ? 9 : 12).padding(.vertical, compact ? 4 : 6)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(running ? session.kind.color.opacity(0.14) : .white.opacity(hovering || open ? 0.09 : 0.04)))
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Anim.peek) { hovering = h } }
        .contextMenu {
            Button(L("Responder…"), action: start)
            if bridge.queuedText(session.id, session.kind) != nil { Button(L("Cancelar resposta guardada")) { bridge.cancelQueued(session.id, session.kind) } }
        }
        .accessibilityElement(children: .contain).accessibilityAction(named: L("Responder"), start)
    }

    private var subtitle: String? {
        if let status { return status }
        if bridge.queuedText(session.id, session.kind) != nil { return L("Resposta guardada para quando terminar") }
        let p = session.project.isEmpty ? nil : session.project
        guard let f = finish else { return p }
        let t = f.date.formatted(date: .omitted, time: .shortened)
        return p.map { "\($0) · \(t)" } ?? L("Terminou às \(t)")
    }

    private var field: some View {
        HStack(spacing: 6) {
            TextField("", text: $bridge.draft, prompt: Text(running && (session.kind == .claude || session.kind == .codex) ? L("Enviar ao \(session.kind.displayName) quando terminar") : L("Responder ao \(session.kind.displayName)")).foregroundStyle(.white.opacity(0.5)))
                .textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(.white).focused($focus)
                .padding(.horizontal, 11).frame(height: 27).background(Capsule().fill(.white.opacity(0.13)))
                .onSubmit(send).onExitCommand(perform: stop)
            GlassCircleButton(systemName: "arrow.up", size: 26, tint: session.kind.color.opacity(0.8), action: send)
                .disabled(bridge.draft.trimmingCharacters(in: .whitespaces).isEmpty).help(L("Enviar"))
        }
        .onAppear {
            vm.notesFocused = true
            NSApp.windows.first { $0 is NotchPanel }?.makeKey()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { focus = true }
        }
        .onDisappear { vm.notesFocused = false }
    }

    private func start() {
        Haptics.tap()
        if session.kind == .claude && !Prefs.shared.agentReply { SettingsWindow.shared.show(.agents); return }    // precisa ligar a integração antes
        if bridge.composing != session.id { bridge.draft = "" }
        withAnimation(Anim.tab) { bridge.composing = session.id }
    }
    private func stop() { withAnimation(Anim.tab) { bridge.composing = nil } }
    private func send() {
        let t = bridge.draft.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }
        stop(); bridge.draft = ""; status = L("Enviando…")
        bridge.reply(session.id, session.kind, text: t, running: running) { r in
            status = switch r { case .sent: L("Resposta enviada"); case .queued: session.kind == .codex ? L("Na fila do Codex") : nil; case .waiting: L("O Codex recebe ao abrir a conversa"); case .copied: L("Texto copiado: cole na conversa") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { status = nil }
        }
    }
}

/// Pergunta do agente no notch: uma por vez, com as opções dele, ou texto livre. Também mostra pedidos de permissão.
struct AgentAskView: View {
    let ask: AgentAsk
    @ObservedObject private var center = AlertCenter.shared
    @LState private var index = 0
    @LState private var answers: [String: String] = [:]
    @LState private var picked: Set<String> = []
    @LState private var text = ""
    @FocusState private var focus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                AgentLogo(kind: ask.kind, size: 18)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(ask.kind.color)
                if !ask.project.isEmpty { Text(ask.project).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(1) }
                Spacer()
                if case .questions(let q) = ask.body, q.count > 1 { Text(L("\(index + 1) de \(q.count)")).font(.system(size: 11)).monospacedDigit().foregroundStyle(.white.opacity(0.5)) }
                Button { AgentBridge.shared.openInAgent(ask) } label: {
                    Label(L("Ver no app"), systemImage: "arrow.up.forward").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 9).frame(height: 22).background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule())
                }
                .buttonStyle(PressScaleStyle()).help(L("Responder no app do agente"))
            }
            switch ask.body {
            case .questions(let qs): question(qs[min(index, qs.count - 1)], qs)
            case .permission(let tool, let detail): permission(tool, detail)
            }
        }
        .onChange(of: ask.id) { _, _ in index = 0; answers = [:]; picked = []; text = "" }
    }
    private var title: String { if case .permission = ask.body { return L("\(ask.kind.displayName) pede permissão") }; return L("\(ask.kind.displayName) pergunta") }

    @ViewBuilder private func question(_ q: AgentAsk.Question, _ qs: [AgentAsk.Question]) -> some View {
        Text(q.text).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white).lineLimit(3).fixedSize(horizontal: false, vertical: true).help(q.text)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
            ForEach(Array(q.options.enumerated()), id: \.offset) { _, o in
                let on = picked.contains(o.label)
                Button {
                    Haptics.tap()
                    if q.multi { if on { picked.remove(o.label) } else { picked.insert(o.label) } } else { commit(o.label, q, qs) }
                } label: {
                    HStack(spacing: 7) {
                        if q.multi { Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 13)).foregroundStyle(on ? ask.kind.color : .white.opacity(0.4)) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(o.label).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            if !o.detail.isEmpty { Text(o.detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)) }
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 11).frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? ask.kind.color.opacity(0.35) : .white.opacity(0.11))).contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle(scale: 0.97)).help(o.detail.isEmpty ? o.label : "\(o.label): \(o.detail)")
            }
        }
        HStack(spacing: 7) {
            TextField("", text: $text, prompt: Text(L("Outra resposta")).foregroundStyle(.white.opacity(0.5))).textFieldStyle(.plain).font(.system(size: 12)).foregroundStyle(.white)
                .focused($focus).padding(.horizontal, 12).frame(height: 28).background(Capsule().fill(.white.opacity(0.1)))
                .simultaneousGesture(TapGesture().onEnded { center.replying = true; NSApp.windows.first { $0 is NotchPanel }?.makeKey(); focus = true })
                .onSubmit { send(q, qs) }.onExitCommand { center.replying = false; focus = false }
            GlassCircleButton(systemName: "arrow.up", size: 28, tint: ask.kind.color.opacity(0.85)) { send(q, qs) }
                .disabled(picked.isEmpty && text.trimmingCharacters(in: .whitespaces).isEmpty).help(L("Enviar"))
        }
    }
    private func send(_ q: AgentAsk.Question, _ qs: [AgentAsk.Question]) {
        let t = text.trimmingCharacters(in: .whitespaces)
        let all = q.options.map(\.label).filter(picked.contains) + (t.isEmpty ? [] : [t])
        if !all.isEmpty { commit(all.joined(separator: ", "), q, qs) }
    }
    private func commit(_ a: String, _ q: AgentAsk.Question, _ qs: [AgentAsk.Question]) {
        answers[q.text] = a; picked = []; text = ""
        if index + 1 < qs.count { withAnimation(Anim.tab) { index += 1 } } else { AgentBridge.shared.answer(ask, answers) }
    }

    @ViewBuilder private func permission(_ tool: String, _ detail: String) -> some View {
        ScrollView {
            Text(detail.isEmpty ? tool : detail).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.white.opacity(0.9)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        }
        .frame(height: 64).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.08)))
        HStack(spacing: 8) {
            Text(tool).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            Spacer()
            GlassCapsuleButton { AgentBridge.shared.decide(ask, allow: false) } label: { Text(L("Negar")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 6) }
            GlassCapsuleButton(tint: BatteryColor.ok.opacity(0.7)) { AgentBridge.shared.decide(ask, allow: true) } label: { Text(L("Permitir uma vez")).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 6) }
        }
    }
}
