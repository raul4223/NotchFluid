import AppKit
import SwiftUI
import Combine

final class NotchWindowController {
    let vm = NotchViewModel()
    private var panel: NotchPanel!
    private var monitors: [Any] = []
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var closeWorkItem: DispatchWorkItem?
    private var hoverWorkItem: DispatchWorkItem?

    private var blob: BlobView!
    private var bag = Set<AnyCancellable>()
    private var lastHoverAt: TimeInterval = 0

    func show() {
        let geo = NotchGeometry.current()
        vm.notchSize = geo.notchSize
        vm.syncInitial()
        panel = NotchPanel(contentRect: frame(for: geo))

        // Camadas: vidro nativo (atrás) → bolha em Core Animation → conteúdo SwiftUI (na frente).
        let size = NotchMetrics.panelSize
        let bounds = NSRect(origin: .zero, size: size)
        let container = NotchContainerView(frame: bounds)
        container.wantsLayer = true

        let glassHolder = NSView(frame: bounds)                     // a máscara vai no holder (não no vidro)
        glassHolder.autoresizingMask = [.width, .height]
        let glass = NSGlassEffectView(frame: bounds)
        glass.style = .clear
        // Variante interna "lente limpa": sem desfoque, só refração na borda (o Liquid Glass transparente
        // da Apple). Os estilos públicos .clear/.regular desfocam muito o fundo numa janela flutuante.
        let canVariant = glass.responds(to: NSSelectorFromString("set_variant:"))
        let defaultVariant = canVariant ? glass.value(forKey: "_variant") : nil
        Prefs.shared.$frosted.sink { frosted in
            // fosco = vidro padrão do sistema (.regular, desfoca); senão a lente limpa
            glass.style = frosted ? .regular : .clear
            if canVariant { glass.setValue(frosted ? (defaultVariant ?? 0) : 11, forKey: "_variant") }
        }.store(in: &bag)
        glass.cornerRadius = 0
        glass.autoresizingMask = [.width, .height]
        glassHolder.addSubview(glass)

        blob = BlobView(frame: bounds)
        blob.autoresizingMask = [.width, .height]
        blob.notchHeight = geo.notchSize.height

        let contentHolder = NSView(frame: bounds)
        contentHolder.autoresizingMask = [.width, .height]
        let host = NSHostingView(rootView: NotchRootView().environmentObject(vm))
        host.sizingOptions = []                        // não deixar o SwiftUI redimensionar a janela
        host.safeAreaRegions = []                      // sem safe area do notch (deslocava o conteúdo)
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        contentHolder.addSubview(host)

        container.addSubview(glassHolder)
        container.addSubview(blob)
        container.addSubview(contentHolder)
        blob.attach(glass: glassHolder, content: contentHolder)
        glass.autoresizingMask = []
        blob.glassEffect = glass
        panel.contentView = container

        // física ↔ estado
        blob.jump(to: vm.toTarget)
        blob.isShowingOpenContent = { [weak self] in self?.vm.displayOpen ?? false }
        blob.onCollapsed = { [weak self] in self?.vm.contentDidCollapse() }
        vm.onTarget = { [weak self] t, k in self?.blob.setTarget(t, kind: k) }
        vm.$pulseTick.dropFirst().sink { [weak self] _ in self?.blob.pulse() }.store(in: &bag)
        Prefs.shared.$paletteID.combineLatest(Prefs.shared.$customColorHex)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.blob.setPalette(Prefs.shared.palette) }
            .store(in: &bag)
        Prefs.shared.$transparency.sink { [weak self] t in
            self?.blob.setTransparency(t)
            glass.tintColor = Prefs.shared.palette.deep.withAlphaComponent(0.28 * (1 - t))
        }.store(in: &bag)

        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        installMonitors()
        vm.onStateChange = { [weak self] s in
            self?.updateMousePassThrough(NSEvent.mouseLocation)
            if s != .open { self?.blob.endHover() }
        }

        // ⌥⌘+letra: abre direto no módulo; repetir o atalho fecha
        HotKeys.shared.handler = { [weak self] m in
            guard let self else { return }
            if self.vm.state == .open && self.vm.tab == m.tab { self.vm.hotkeyHold = false; self.vm.close(); return }
            self.vm.hotkeyHold = true
            self.vm.open(m.tab)
        }
        HotKeys.shared.register()
        SettingsWindow.shared.vm = vm

        // Argumento de linha de comando para verificação visual: --open home|tray|onboarding|drop
        let args = CommandLine.arguments
        if args.contains("--show-settings") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { SettingsWindow.shared.show() } }
        if args.contains("--demo-clock") {
            // Gravação do README: abre o Relógio, monta 15 min com os atalhos, inicia e fecha.
            let t = TimerModel.shared
            t.reset()
            func at(_ d: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + d, execute: f) }
            at(0.8) { self.vm.isPinned = true; self.vm.open(.timer) }
            at(2.0) { withAnimation(Anim.tab) { t.add(300) } }
            at(2.7) { withAnimation(Anim.tab) { t.add(600) } }
            at(3.4) { withAnimation(Anim.tab) { t.add(1) } }
            at(4.1) { t.start() }
            at(6.8) { self.vm.isPinned = false; self.vm.close() }
            at(8.0) { t.reset() }
        } else if args.contains("--animate-loop") {
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                guard let vm = self?.vm else { return }
                if vm.state == .open { vm.close() } else { vm.open(.home) }
            }
        } else if let i = args.firstIndex(of: "--open"), i + 1 < args.count, let t = NotchTab(rawValue: args[i + 1]) {
            vm.isPinned = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.vm.open(t) }
            if args.contains("--edit-home") {   // abre o Recanto já em edição (capturas/testes)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    NotificationCenter.default.post(name: .nfEditHome, object: nil)
                }
            }
        } else if !Settings.didOnboard {
            vm.open(.onboarding)
        }
    }

    func reposition() {
        let geo = NotchGeometry.current()
        vm.notchSize = geo.notchSize
        vm.retarget(.morph)
        panel.setFrame(frame(for: geo), display: true)
    }

    private func frame(for geo: NotchGeometry) -> NSRect {
        let s = geo.screen.frame, p = NotchMetrics.panelSize
        return NSRect(x: s.midX - p.width / 2, y: s.maxY - p.height, width: p.width, height: p.height)
    }

    /// Retângulo (coordenadas de tela) da forma visível no estado atual.
    private func visibleShapeRect(margin: CGFloat) -> NSRect {
        let size = vm.currentShapeSize
        let f = panel.frame
        return NSRect(x: f.midX - size.width / 2 - margin, y: f.maxY - size.height - margin,
                      width: size.width + margin * 2, height: size.height + margin * 2)
    }

    private func installMonitors() {
        let handler: (NSEvent) -> Void = { [weak self] e in self?.handleMouse(e) }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { handler($0); return $0 }) { monitors.append(l) }
    }

    private func handleMouse(_ e: NSEvent) {
        let p = NSEvent.mouseLocation
        if e.type == .leftMouseUp { vm.isDraggingOut = false }
        // Arraste de ARQUIVO de verdade: o pasteboard de drag precisa ter mudado desde o último clique.
        // (Ele guarda os tipos do arraste anterior; sem isso, arrastar uma janela perto do notch abria o modo drop.)
        let dragPB = NSPasteboard(name: .drag)
        if e.type == .leftMouseDown { dragChangeCount = dragPB.changeCount }
        let draggingFile = e.type == .leftMouseDragged && dragPB.changeCount != dragChangeCount
            && dragPB.types?.contains(.fileURL) == true
        // ao arrastar arquivo, a área sensível é mais generosa (fácil de "acertar" o notch)
        let hot = visibleShapeRect(margin: draggingFile ? 40 : (vm.state == .closed ? 6 : 14)).contains(p)
        updateMousePassThrough(p, draggingFile: draggingFile)

        switch vm.state {
        case .closed, .peek:
            if hot && draggingFile { vm.open(.drop); return }           // arrastar arquivo abre Bandeja + AirDrop
            if hot {
                if vm.state == .closed { vm.setPeek(true) }
                feedHover(p, strength: 0.6)                                   // a gota é puxada pelo cursor
                // Clique abre NA HORA — exceto em cima dos bloquinhos agente/mídia (faixa abaixo do notch),
                // que só escolhem o que aparece nas asas.
                if e.type == .leftMouseDown {
                    let r = visibleShapeRect(margin: 0)
                    let inChooserBand = vm.chooserVisible && p.y < r.maxY - vm.notchSize.height
                    if !inChooserBand {
                        hoverWorkItem?.cancel(); hoverWorkItem = nil
                        vm.open(nil)
                        return
                    }
                }
                // com os bloquinhos, o hover espera um pouco mais para abrir (dá tempo de escolher)
                let delay = vm.chooserVisible ? max(0.9, Settings.hoverDelay) : Settings.hoverDelay
                if Settings.openOnHover {
                    guard hoverWorkItem == nil else { return }
                    let w = DispatchWorkItem { [weak self] in self?.hoverWorkItem = nil; self?.vm.open(nil) }
                    hoverWorkItem = w
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
                }
            } else {
                hoverWorkItem?.cancel(); hoverWorkItem = nil
                if vm.state == .peek { vm.setPeek(false); blob.endHover() }
            }
        case .open:
            if hot && draggingFile && vm.tab == .home { vm.open(.drop) }
            if hot {
                vm.hotkeyHold = false                                         // o mouse chegou: volta ao normal
                let r = visibleShapeRect(margin: 0)
                let nearBottom = p.y < r.minY + r.height * 0.45
                feedHover(p, strength: nearBottom ? 1 : 0.25)
            } else { blob.endHover() }
            // pré-visualização dos Ajustes: clicar fora da bolha solta e fecha o notch
            if e.type == .leftMouseDown && !hot && vm.previewPinned {
                vm.previewPinned = false; vm.isPinned = false; vm.close(); return
            }
            let writing = vm.notesFocused && visibleShapeRect(margin: 60).contains(p)
            if hot || vm.isPinned || vm.isDraggingOut || writing || vm.hotkeyHold { closeWorkItem?.cancel(); closeWorkItem = nil; return }
            guard closeWorkItem == nil else { return }
            let w = DispatchWorkItem { [weak self] in
                self?.closeWorkItem = nil
                self?.vm.close()
            }
            closeWorkItem = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
        }
    }

    /// O painel é bem maior que a bolha (900×480, transparente). Ele só pega o mouse quando o cursor
    /// está sobre a bolha; fora dela os cliques passam para as janelas de baixo (ex.: barra de título
    /// dos Ajustes, que abre logo abaixo do notch e ficava bloqueada).
    private func updateMousePassThrough(_ p: NSPoint, draggingFile: Bool = false) {
        let grab: Bool
        if vm.state == .closed { grab = false }
        else { grab = vm.isDraggingOut || visibleShapeRect(margin: draggingFile ? 40 : 14).contains(p) }
        if panel.ignoresMouseEvents == grab { panel.ignoresMouseEvents = !grab }
    }

    /// Repassa a posição do cursor para a física (30 Hz).
    private func feedHover(_ p: NSPoint, strength: CGFloat) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastHoverAt >= 0.033 else { return }
        lastHoverAt = now
        let r = visibleShapeRect(margin: 0)
        blob.hover(fraction: (p.x - r.minX) / max(r.width, 1), strength: strength)
    }
}
