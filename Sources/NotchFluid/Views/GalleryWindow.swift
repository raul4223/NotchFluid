import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Galeria do Recanto: monta os widgets com prévia real. Nada muda no notch até apertar Concluir.
final class GalleryWindow {
    static let shared = GalleryWindow()
    weak var vm: NotchViewModel?
    private var window: NSWindow?

    func show() {
        guard let vm else { return }
        vm.isPinned = false; vm.hotkeyHold = false; vm.close()
        let draft = GalleryDraft()
        let w = window ?? {
            let w = SettingsNSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 720),
                                     styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = L("Galeria do Recanto")
            w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
            w.isMovableByWindowBackground = false
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(white: 0.07, alpha: 1)
            w.minSize = NSSize(width: 900, height: 560)
            window = w
            // fechar solta as prévias (nada fica medindo CPU por trás)
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak w] _ in w?.contentView = nil }
            return w
        }()
        w.contentView = NSHostingView(rootView: GalleryView(draft: draft, close: { [weak w] in w?.performClose(nil) }).environmentObject(vm))
        let s = NotchGeometry.current().screen.visibleFrame
        var f = w.frame; f.size.height = min(f.height, s.height - 24)
        f.origin = NSPoint(x: s.midX - f.width / 2, y: s.midY - f.height / 2)
        w.setFrame(f, display: false)
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
}

final class GalleryDraft: ObservableObject {
    @Published var widgets = Prefs.shared.homeWidgets
    @Published var widths = Prefs.shared.homeWidths
    @Published var note: String?

    var sizes: [CGFloat] { HomeLayout.widths(widgets, in: HomeLayout.available, custom: widths) }
    func add(_ w: HomeWidget, at i: Int? = nil) {
        guard !widgets.contains(w) else { return }
        guard HomeLayout.fits(widgets + [w]) else { say(L("\(w.title) não cabe. Tire um widget para abrir espaço.")); return }
        Haptics.tap()
        withAnimation(Anim.tab) { widgets.insert(w, at: min(i ?? widgets.count, widgets.count)) }
    }
    func remove(_ w: HomeWidget) { Haptics.tap(); withAnimation(Anim.tab) { widgets.removeAll { $0 == w }; widths[w.rawValue] = nil } }
    func apply(_ ws: [HomeWidget]) { Haptics.tap(); withAnimation(Anim.tab) { widgets = ws; widths = [:] } }
    func save() { Prefs.shared.homeWidths = widths; Prefs.shared.homeWidgets = widgets }
    func say(_ t: String) {
        withAnimation(Anim.peek) { note = t }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if self.note == t { withAnimation(Anim.peek) { self.note = nil } } }
    }
}

struct GalleryView: View {
    @ObservedObject var draft: GalleryDraft
    let close: () -> Void
    @LState private var showPresets = false
    @LState private var category = HomeWidget.Category.all
    @LState private var query = ""

    private var results: [HomeWidget] {
        HomeWidget.allCases.filter { w in
            (category == .all || w.category == category) &&
            (query.isEmpty || (w.title + " " + w.subtitle).localizedStandardContains(query))
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                segmented([L("Galeria"), L("Modelos")], showPresets ? 1 : 0) { showPresets = $0 == 1 }
                Spacer()
                pill(L("Restaurar")) { draft.apply(HomeWidget.defaults) }
                pill(L("Cancelar"), action: close).keyboardShortcut(.cancelAction)
                pill(L("Concluir"), prominent: true) { draft.save(); close() }.keyboardShortcut(.defaultAction)
            }
            .padding(.leading, 64)
            preview
            Text(draft.note ?? L("Arraste a borda direita para redimensionar, arraste os cartões para reordenar ou traga um widget da galeria."))
                .font(.system(size: 12)).foregroundStyle(draft.note == nil ? .white.opacity(0.5) : ClockColors.orange)
            if showPresets { presets } else { gallery }
        }
        .padding(.horizontal, 24).padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(LinearGradient(colors: [Color(nsColor: Prefs.shared.palette.deep).opacity(0.55), .black.opacity(0.2)], startPoint: .top, endPoint: .bottom))
        .ignoresSafeArea()
        .environment(\.nfPreview, true)
        .preferredColorScheme(.dark)
    }

    // MARK: prévia

    @LState private var dragging: HomeWidget?
    @LState private var dragX: CGFloat = 0
    @LState private var resizeStart: [CGFloat]?
    @LState private var dropping = false

    private var preview: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(LinearGradient(colors: [Color(nsColor: Prefs.shared.palette.glow).opacity(0.75), Color(nsColor: Prefs.shared.palette.deep)], startPoint: .topLeading, endPoint: .bottomTrailing))
            bar.padding(.horizontal, 34).padding(.top, 16).padding(.bottom, 20)
                .background(UnevenRoundedRectangle(bottomLeadingRadius: 44, bottomTrailingRadius: 44, style: .continuous).fill(.black.opacity(0.9)))
        }
        .frame(height: 246)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay { if dropping { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.nfBlue, lineWidth: 2) } }
        .onDrop(of: [.plainText], isTargeted: $dropping) { ps in
            _ = ps.first?.loadObject(ofClass: NSString.self) { o, _ in
                if let s = o as? String, let w = HomeWidget(rawValue: s) { DispatchQueue.main.async { draft.add(w) } }
            }
            return true
        }
    }

    private var bar: some View {
        let ws = draft.widgets, sizes = draft.sizes
        let used = sizes.reduce(0, +) + HomeLayout.spacing * CGFloat(max(ws.count - 1, 0))
        let free = HomeLayout.available - used
        return HStack(spacing: HomeLayout.spacing) {
            ForEach(Array(ws.enumerated()), id: \.element) { i, w in card(w, i, sizes) }
            if free > 70 {
                VStack(spacing: 6) {
                    Image(systemName: "plus").font(.system(size: 18, weight: .medium))
                    if free > 110 { Text(L("Adicionar widget")).font(.system(size: 11, weight: .medium)) }
                }
                .foregroundStyle(.white.opacity(0.4)).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 5])).foregroundStyle(.white.opacity(0.18)))
            }
        }
        .frame(width: HomeLayout.available, height: 194, alignment: .leading)
    }

    private func card(_ w: HomeWidget, _ i: Int, _ sizes: [CGFloat]) -> some View {
        HomeWidgetView(widget: w).allowsHitTesting(false)
            .frame(width: sizes[i], height: 194)
            .widgetCard(glow: true).clipped()
            .overlay(Color.white.opacity(0.001).gesture(reorder(w)))
            .overlay(alignment: .topTrailing) {
                Button { draft.remove(w) } label: {
                    Image(systemName: "minus").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white).frame(width: 22, height: 22)
                        .background(Circle().fill(Color(white: 0.28))).contentShape(Circle())
                }
                .buttonStyle(PressScaleStyle()).padding(6).help(L("Tirar \(w.title)")).accessibilityLabel(L("Tirar \(w.title)"))
            }
            .overlay(alignment: .trailing) {
                if w.flexible {
                    Capsule().fill(.white.opacity(0.55)).frame(width: 4, height: 34).frame(width: 18, height: 100).contentShape(Rectangle())
                        .offset(x: 9).onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
                        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { v in
                                let s = resizeStart ?? sizes
                                if resizeStart == nil { resizeStart = sizes }
                                let n = HomeLayout.resize(draft.widgets, s, index: i, by: v.translation.width, in: HomeLayout.available)
                                draft.widths = Dictionary(uniqueKeysWithValues: zip(draft.widgets.map(\.rawValue), n.map(Double.init)))
                            }
                            .onEnded { _ in resizeStart = nil })
                        .accessibilityHidden(true)
                }
            }
            .offset(x: dragging == w ? dragX : 0)
            .scaleEffect(dragging == w ? 1.03 : 1).zIndex(dragging == w ? 1 : 0)
            .contextMenu {
                Button(L("Mover para a esquerda")) { swap(i, i - 1) }.disabled(i == 0)
                Button(L("Mover para a direita")) { swap(i, i + 1) }.disabled(i == draft.widgets.count - 1)
                Button(L("Tamanho automático")) { withAnimation(Anim.tab) { draft.widths[w.rawValue] = nil } }
                Divider()
                Button(L("Tirar")) { draft.remove(w) }
            }
            .transition(.scale(scale: 0.8).combined(with: .opacity))
    }

    /// A posição vem do dedo menos a posição atual do cartão, para ele não "pular" quando a ordem muda.
    @LState private var grab: CGFloat = 0
    private func reorder(_ w: HomeWidget) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { v in
                guard let i = draft.widgets.firstIndex(of: w) else { return }
                if dragging != w { dragging = w; grab = v.startLocation.x - originX(i) }
                let x = v.location.x - grab                 // borda esquerda desejada
                let size = draft.sizes
                dragX = x - originX(i)
                if dragX > 0, i + 1 < size.count, dragX > size[i + 1] / 2 { swap(i, i + 1); dragX = x - originX(i + 1) }
                else if dragX < 0, i > 0, -dragX > size[i - 1] / 2 { swap(i, i - 1); dragX = x - originX(i - 1) }
            }
            .onEnded { _ in withAnimation(Anim.tab) { dragging = nil; dragX = 0 } }
    }
    private func originX(_ i: Int) -> CGFloat { draft.sizes.prefix(i).reduce(0) { $0 + $1 + HomeLayout.spacing } }
    private func swap(_ a: Int, _ b: Int) {
        guard draft.widgets.indices.contains(a), draft.widgets.indices.contains(b) else { return }
        withAnimation(Anim.tab) { draft.widgets.swapAt(a, b) }
    }

    // MARK: catálogo

    private var gallery: some View {
        VStack(spacing: 12) {
            HStack {
                segmented(HomeWidget.Category.allCases.map(\.title), HomeWidget.Category.allCases.firstIndex(of: category)!) { category = HomeWidget.Category.allCases[$0] }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                    TextField(L("Buscar"), text: $query).textFieldStyle(.plain)
                }
                .font(.system(size: 13)).padding(.horizontal, 12).frame(width: 190, height: 32).background(Capsule().fill(.white.opacity(0.1)))
            }
            ScrollView {
                if results.isEmpty { Text(L("Nenhum widget com “\(query)”")).foregroundStyle(.white.opacity(0.5)).padding(40) }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
                    ForEach(results) { w in CatalogCard(widget: w, added: draft.widgets.contains(w)) { draft.widgets.contains(w) ? draft.remove(w) : draft.add(w) } }
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.never)
        }
    }

    private static let models: [(String, String, [HomeWidget])] = [
        (L("Padrão"), L("Notas, espelho e relógio"), HomeWidget.defaults),
        (L("Meu dia"), L("Calendário, relógio e baterias"), [.calendar, .timer]),
        (L("Música"), L("Player, baterias dos fones e agenda"), [.media, .batteries, .calendar]),
        (L("Foco"), L("Relógio, notas e tela acordada"), [.timer, .notes, .awake]),
        ("Dev", L("Agentes, sistema e música"), [.agents, .system, .media]),
        ("Mac", L("Sistema, baterias e downloads"), [.system, .batteries, .downloads]),
    ]
    private var presets: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                ForEach(Self.models, id: \.0) { m in
                    let on = draft.widgets == m.2
                    Button { draft.apply(m.2) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                ForEach(m.2) { w in
                                    Image(systemName: w.icon).font(.system(size: 17)).foregroundStyle(w.color).frame(maxWidth: .infinity).frame(height: 58)
                                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.08)))
                                }
                            }
                            .padding(10).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.black.opacity(0.7)))
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.0).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                                    Text(m.2.map(\.title).joined(separator: ", ")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                                }
                                Spacer()
                                if on { Image(systemName: "checkmark").foregroundStyle(Color.nfBlue) }
                            }
                        }
                        .padding(12).background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.white.opacity(on ? 0.12 : 0.05))).contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle(scale: 0.97))
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.never)
    }

    // MARK: peças

    private func segmented(_ titles: [String], _ sel: Int, _ f: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(titles.enumerated()), id: \.offset) { i, t in
                Button { withAnimation(Anim.tab) { f(i) } } label: {
                    Text(t).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(i == sel ? .white : .white.opacity(0.6)).padding(.horizontal, 15).frame(height: 28)
                        .background { if i == sel { Capsule().fill(.white.opacity(0.18)) } }.contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2).background(Capsule().fill(.white.opacity(0.08)))
    }
    private func pill(_ t: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 16).frame(height: 32)
                .background(Capsule().fill(prominent ? AnyShapeStyle(Color(red: 0.2, green: 0.45, blue: 1)) : AnyShapeStyle(.white.opacity(0.12)))).contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle(scale: 0.95))
    }
}

private struct CatalogCard: View {
    let widget: HomeWidget
    let added: Bool
    let toggle: () -> Void
    @LState private var over = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: widget.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(widget.color).frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.55)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(widget.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text(widget.subtitle).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: added ? "checkmark" : "plus").font(.system(size: 12, weight: .bold)).foregroundStyle(added ? Color.nfBlue : .white.opacity(0.6))
            }
            GeometryReader { g in
                let w = max(widget.minWidth, widget.preferredWidth), k = min(g.size.width / w, g.size.height / 194)
                HomeWidgetView(widget: widget).frame(width: g.size.width / k, height: g.size.height / k).scaleEffect(k)
                    .frame(width: g.size.width, height: g.size.height)
            }
            .frame(height: 122).allowsHitTesting(false)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.black.opacity(0.7)))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(over ? 0.1 : 0.055)))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { over = h } }
        .onTapGesture(perform: toggle)
        .onDrag { NSItemProvider(object: widget.rawValue as NSString) }
        .help(widget.subtitle)
        .accessibilityElement(children: .ignore).accessibilityLabel(widget.title).accessibilityAddTraits(added ? [.isButton, .isSelected] : .isButton).accessibilityAction { toggle() }
    }
}
