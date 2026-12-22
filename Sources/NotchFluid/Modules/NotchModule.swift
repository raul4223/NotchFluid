import SwiftUI
import Carbon.HIToolbox

/// Módulos da grade (estilo Vorssaint). O rawValue é o mesmo do `NotchTab` correspondente.
enum NotchModule: String, CaseIterable, Identifiable {
    case home, tray, media, system, calendar, notifications, timer, downloads, agents, observe
    var id: String { rawValue }
    var tab: NotchTab { NotchTab(rawValue: rawValue)! }

    var title: String {
        switch self {
        case .home: L("Recanto")
        case .tray: L("Bandeja")
        case .media: L("Mídia")
        case .system: L("Sistema")
        case .calendar: L("Calendário")
        case .notifications: L("Notificações")
        case .timer: L("Relógio")
        case .downloads: "Downloads"
        case .agents: L("Agentes de IA")
        case .observe: L("Observar")
        }
    }
    var icon: String {
        switch self {
        case .home: "house"
        case .tray: "tray.full"
        case .media: "music.note"
        case .system: "gauge.with.dots.needle.50percent"
        case .calendar: "calendar"
        case .notifications: "bell"
        case .timer: "timer"
        case .downloads: "arrow.down.circle"
        case .agents: "sparkles"
        case .observe: "eye"
        }
    }
    var color: Color {
        switch self {
        case .calendar: Color(red: 1, green: 0.33, blue: 0.33)
        case .timer: Color(red: 1, green: 0.6, blue: 0.2)
        case .media: Color(red: 1, green: 0.4, blue: 0.6)
        case .home: Color.nfBlue
        default: .white
        }
    }
    /// Letra do atalho ⌥⌘ e o keycode virtual correspondente.
    var key: (letter: String, code: Int) {
        switch self {
        case .home: ("H", kVK_ANSI_H)
        case .tray: ("B", kVK_ANSI_B)
        case .media: ("M", kVK_ANSI_M)
        case .system: ("I", kVK_ANSI_I)
        case .calendar: ("A", kVK_ANSI_A)
        case .notifications: ("N", kVK_ANSI_N)
        case .timer: ("R", kVK_ANSI_R)
        case .downloads: ("D", kVK_ANSI_D)
        case .agents: ("G", kVK_ANSI_G)
        case .observe: ("O", kVK_ANSI_O)
        }
    }
    var shortcut: String { "⌥⌘" + key.letter }
}

/// Atalhos globais ⌥⌘+letra (Carbon RegisterEventHotKey — não precisa de permissão de Acessibilidade).
final class HotKeys {
    static let shared = HotKeys()
    /// nil = atalho do player em tela cheia (⌥⌘P).
    var handler: ((NotchModule?) -> Void)?
    private static let playerID = 100
    private var refs: [EventHotKeyRef?] = []
    private var installed = false

    func register() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let idx = Int(hk.id)
            DispatchQueue.main.async {
                if idx == HotKeys.playerID { HotKeys.shared.handler?(nil) }
                else if idx < NotchModule.allCases.count { HotKeys.shared.handler?(NotchModule.allCases[idx]) }
            }
            return noErr
        }, 1, &spec, nil, nil)
        for (i, m) in NotchModule.allCases.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4E465448), id: UInt32(i))   // 'NFTH'
            RegisterEventHotKey(UInt32(m.key.code), UInt32(optionKey | cmdKey), id, GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
        var ref: EventHotKeyRef?
        RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(optionKey | cmdKey),
                            EventHotKeyID(signature: OSType(0x4E465448), id: UInt32(Self.playerID)), GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }
}

/// Grade de módulos: clique abre; o selo no canto fixa o módulo que aparece ao abrir o notch.
struct ModuleGridView: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var prefs = Prefs.shared
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        LazyVGrid(columns: cols, spacing: 10) {
            ForEach(Array(NotchModule.allCases.enumerated()), id: \.element) { i, m in
                ModuleTile(module: m, pinned: prefs.pinnedModule == m.rawValue) {
                    Haptics.tap()
                    vm.select(m.tab)
                } pin: {
                    Haptics.tap()
                    withAnimation(Anim.peek) { prefs.pinnedModule = m.rawValue }
                }
                .staggerIn(i)
            }
        }
        .padding(.top, 2)
    }
}

private struct ModuleTile: View {
    let module: NotchModule
    let pinned: Bool
    let open: () -> Void
    let pin: () -> Void
    @LState private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(spacing: 5) {
                Image(systemName: module.icon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(module.color)
                    .frame(height: 24)
                Text(module.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(module.shortcut).font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .frame(maxWidth: .infinity, minHeight: 82)
            .bubble(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(pinned ? 0.55 : (hovering ? 0.25 : 0)), lineWidth: 1.2)
            }
            .overlay(alignment: .topTrailing) {
                Button(action: pin) {
                    Image(systemName: pinned ? "checkmark.circle.fill" : "pin.circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(pinned ? .white : .white.opacity(0.55))
                        .padding(6)
                }
                .buttonStyle(.plain)
                .opacity(pinned || hovering ? 1 : 0)
                .help(pinned ? L("Exibido ao abrir o notch") : L("Fixar: exibir este ao abrir o notch"))
            }
            .scaleEffect(hovering ? 1.03 : 1)
            .animation(Anim.peek, value: hovering)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressScaleStyle(scale: 0.94))
        .onHover { hovering = $0 }
        .contextMenu {
            Button(pinned ? L("Já é o módulo fixo") : L("Fixar ao abrir o notch"), action: pin).disabled(pinned)
        }
    }
}
