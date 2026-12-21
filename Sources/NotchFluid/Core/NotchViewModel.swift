import SwiftUI
import Combine

enum NotchState { case closed, peek, open }
struct ShapeTarget: Equatable { var w: CGFloat; var h: CGFloat; var topR: CGFloat; var bottomR: CGFloat }
enum ShapeKind { case open, close, morph, peek }
enum NotchTab: String, CaseIterable {
    case home, tray, onboarding, drop, grid
    // módulos (estilo grade): mesmo rawValue de NotchModule
    case media, system, calendar, notifications, timer, downloads, agents, observe
}
enum WingChoice: String { case agent, media }

enum NotchMetrics {
    static let panelSize = CGSize(width: 1040, height: 520)  // janela fixa e transparente; só a forma é desenhada. Folga para o quique com fluidez alta (a bolha passa de 840 de largura) e o onboarding de 430 + sombra
    static let openSize  = CGSize(width: 840, height: 266)   // forma aberta (Recanto/Bandeja)
    static let onboardingSize = CGSize(width: 660, height: 440)
    static let peekGrow  = CGSize(width: 14, height: 5)      // quanto cresce no hover
    static let activityExtraWidth: CGFloat = 120             // largura extra quando há live activity
}

final class NotchViewModel: ObservableObject {
    @Published private(set) var state: NotchState = .closed { didSet { onStateChange?(state) } }
    @Published var tab: NotchTab = .home { didSet { if state == .open { retarget(.morph) } } }
    @Published var notchSize: CGSize = .init(width: 200, height: 32)
    @Published var shapeTrigger = 0                 // dispara o keyframeAnimator da forma
    private(set) var fromTarget = ShapeTarget(w: 200, h: 32, topR: 6, bottomR: 10)
    private(set) var toTarget = ShapeTarget(w: 200, h: 32, topR: 6, bottomR: 10)
    private(set) var shapeKind: ShapeKind = .morph
    @Published var isPinned = false
    var previewPinned = false                       // aberto pela pré-visualização dos Ajustes
    @Published var hasLiveActivity = false          // timer rodando, evento próximo ou música tocando
    @Published var peekOffsetX: CGFloat = 0         // gota "puxada" na direção do cursor
    @Published var notesFocused = false             // editor de Notas com foco
    var isDraggingOut = false                       // arrastando item da Bandeja para fora
    @Published var pulseTick = 0                    // pulsos do rim light (timer terminou)
    var onStateChange: ((NotchState) -> Void)?
    /// Novo alvo da forma → motor da bolha (Core Animation).
    var onTarget: ((ShapeTarget, ShapeKind) -> Void)?
    /// Conteúdo "aberto" na tela (fica true durante o fechamento até a bolha encolher — sem sumir de uma vez).
    @Published private(set) var displayOpen = false
    private(set) var lastOpenTarget = ShapeTarget(w: NotchMetrics.openSize.width, h: NotchMetrics.openSize.height, topR: 70, bottomR: 80)
    /// Agente e mídia ao mesmo tempo: qual mostrar nas asas (escolhido nos bloquinhos do hover).
    @Published var wingChoice: WingChoice = WingChoice(rawValue: UserDefaults.standard.string(forKey: "wingChoice") ?? "") ?? .agent {
        didSet { UserDefaults.standard.set(wingChoice.rawValue, forKey: "wingChoice") }
    }
    /// Aberto por atalho de teclado: não fecha sozinho até o mouse passar por cima (ou o atalho ser repetido).
    var hotkeyHold = false
    /// Tamanho em que o conteúdo é diagramado (o aberto mantém o tamanho aberto enquanto a bolha fecha).
    var contentTarget: ShapeTarget { displayOpen ? lastOpenTarget : toTarget }
    /// Agente rodando E mídia tocando: no hover aparecem os dois bloquinhos para escolher.
    var chooserVisible: Bool { state == .peek && !wingsTucked && alert == nil && agentRunning && mediaVisible && !agentToast }

    let timer = TimerModel.shared
    let nowPlaying = NowPlayingService.shared
    let calendar = CalendarService.shared
    private var bag = Set<AnyCancellable>()

    let agents = AgentMonitor.shared
    @Published var agentToast = false               // toast "X terminou" no notch fechado
    @Published var agentRunning = false             // asas de agente
    @Published var mediaVisible = false             // asas de mídia (música/vídeo tocando)
    /// Aviso na tela (volume, bateria, download, mensagem…).
    @Published private(set) var alert: NotchAlert?
    private var alertReplying = false

    init() {
        // qualquer fonte de atividade → recalcula (receive(on: main) garante valor já armazenado)
        Publishers.MergeMany([
            timer.$isRunning.map { _ in () }.eraseToAnyPublisher(),
            StopwatchModel.shared.$isRunning.map { _ in () }.eraseToAnyPublisher(),
            AwakeModel.shared.$isOn.map { _ in () }.eraseToAnyPublisher(),
            calendar.$minutesUntil.map { _ in () }.eraseToAnyPublisher(),
            agents.$running.map { _ in () }.eraseToAnyPublisher(),
            agents.$finished.map { _ in () }.eraseToAnyPublisher(),
            Prefs.shared.$showAgents.map { _ in () }.eraseToAnyPublisher(),
            Prefs.shared.$showMedia.map { _ in () }.eraseToAnyPublisher(),
            nowPlaying.$activeTrack.map { _ in () }.eraseToAnyPublisher(),
            nowPlaying.$isVideo.map { _ in () }.eraseToAnyPublisher(),
            FullscreenMonitor.shared.$frontmostIsFullscreen.map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: .liveActivitiesChanged).map { _ in () }.eraseToAnyPublisher()
        ])
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in self?.recomputeActivity() }
        .store(in: &bag)
        AlertCenter.shared.$current.combineLatest(AlertCenter.shared.$replying)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] a, r in
                guard let self, a != self.alert || r != self.alertReplying else { return }
                self.alert = a; self.alertReplying = r
                if self.state != .open, self.computeTarget() != self.toTarget { self.retarget(.peek) }
            }
            .store(in: &bag)
        Prefs.shared.$roundness
            .dropFirst()
            .debounce(for: .milliseconds(30), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.state == .open else { return }
                self.retarget(.morph)
            }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: .timerDidFinish)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.tab = .home
                self.open(.home)
                self.pulseTick += 1
            }
            .store(in: &bag)
    }

    func recomputeActivity() {
        let p = Prefs.shared
        let toast = p.showAgents && agents.finished != nil
        let running = p.showAgents && !agents.running.isEmpty
        let media = p.showMedia && nowPlaying.activeTrack && !(nowPlaying.isVideo && FullscreenMonitor.shared.frontmostIsFullscreen)
        let other = Settings.liveActivities && (timer.isRunning || StopwatchModel.shared.isRunning || AwakeModel.shared.isOn || calendar.minutesUntil != nil)
        let live = toast || running || media || other
        guard live != hasLiveActivity || toast != agentToast || running != agentRunning || media != mediaVisible else { return }
        hasLiveActivity = live; agentToast = toast; agentRunning = running; mediaVisible = media
        if state != .open, computeTarget() != toTarget { retarget(.peek) }     // as asas "escorrem" para os lados
    }

    /// Asas recolhidas porque o mouse está sobre elas (dá acesso aos ícones da barra de menus).
    @Published private(set) var wingsTucked = false
    func tuckWings(_ on: Bool) {
        guard on != wingsTucked else { return }
        withAnimation(Anim.peek) { wingsTucked = on }
        if state == .peek { state = .closed }
        if state != .open { retarget(.peek) }
    }
    var wingsWidth: CGFloat { wingsTucked ? 0 : closedExtraWidth }

    /// Largura extra do notch fechado conforme a atividade (toast > agente/mídia > timer/calendário).
    var closedExtraWidth: CGFloat {
        if agentToast { return 240 }
        if agentRunning || mediaVisible { return 116 }
        return hasLiveActivity ? NotchMetrics.activityExtraWidth : 0
    }

    var currentShapeSize: CGSize {
        if state != .open, let a = alert { return a.size(notch: notchSize, replying: alertReplying) }
        switch state {
        case .closed: return CGSize(width: notchSize.width + wingsWidth, height: notchSize.height)
        case .peek:
            if chooserVisible {          // bloquinhos de escolha
                return CGSize(width: max(notchSize.width + closedExtraWidth + 30, 330), height: notchSize.height + 54)
            }
            return CGSize(width: notchSize.width + NotchMetrics.peekGrow.width + wingsWidth,
                          height: notchSize.height + NotchMetrics.peekGrow.height)
        case .open:
            switch tab {
            case .onboarding: return NotchMetrics.onboardingSize
            case .drop:       return CGSize(width: 520, height: 170)
            default:          return NotchMetrics.openSize
            }
        }
    }

    var currentRadii: (CGFloat, CGFloat) {
        if state != .open, let a = alert { return a.radii }
        switch state {
        case .closed: return (0, 10)
        case .peek:   return chooserVisible ? (10, 24) : (4, 13)
        case .open:
            let r = CGFloat(Prefs.shared.roundness)
            let base: (CGFloat, CGFloat) = tab == .onboarding ? (120, 130) : (tab == .drop ? (48, 60) : (70, 80))
            return (base.0 * r, base.1 * r)       // NotchShape limita o topo a h * 0.45
        }
    }
    func computeTarget() -> ShapeTarget {
        let s = currentShapeSize, r = currentRadii
        return ShapeTarget(w: s.width, h: s.height, topR: r.0, bottomR: r.1)
    }
    func syncInitial() { fromTarget = computeTarget(); toTarget = fromTarget }
    func retarget(_ k: ShapeKind) {
        let n = computeTarget()
        if k == .morph && n == toTarget { return }
        fromTarget = toTarget; toTarget = n; shapeKind = k
        if state == .open { lastOpenTarget = n }
        shapeTrigger += 1
        onTarget?(n, k)
    }

    func setPeek(_ on: Bool) {
        state = on ? .peek : .closed
        if !on { withAnimation(Anim.peek) { peekOffsetX = 0 } }
        retarget(.peek)
    }
    private var lastPeekOffsetAt: TimeInterval = 0
    func setPeekOffset(_ x: CGFloat) {
        guard state == .peek, abs(x - peekOffsetX) > 0.4 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastPeekOffsetAt >= 0.033 else { return }      // 30 Hz
        lastPeekOffsetAt = now
        withAnimation(Anim.peek) { peekOffsetX = x }
    }
    func open(_ t: NotchTab?) {
        let wasOpen = state == .open
        if let t { tab = t }
        else if !wasOpen { tab = Prefs.shared.pinnedTab }         // módulo fixo escolhido na grade
        if tab == .onboarding { isPinned = true }
        Haptics.tap()
        peekOffsetX = 0
        state = .open
        displayOpen = true
        retarget(wasOpen ? .morph : .open)
    }
    func close() {
        guard !isPinned, state != .closed else { return }
        hotkeyHold = false
        state = .closed
        retarget(.close)
        NotificationCenter.default.post(name: .notchDidClose, object: nil) // Espelho desliga a câmera
    }
    /// A bolha encolheu: agora sim troca para o conteúdo fechado.
    /// Troca de módulo feita PELO USUÁRIO (abas, grade): vira o módulo que abre da próxima vez.
    func select(_ t: NotchTab) {
        withAnimation(Anim.tab) { tab = t }
        if NotchModule(rawValue: t.rawValue) != nil { Prefs.shared.pinnedModule = t.rawValue }
    }

    func contentDidCollapse() {
        guard state != .open, displayOpen else { return }
        displayOpen = false
    }
}
extension Notification.Name { static let notchDidClose = Notification.Name("notchDidClose") }
