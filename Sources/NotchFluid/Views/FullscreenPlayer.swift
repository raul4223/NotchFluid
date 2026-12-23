import SwiftUI
import AppKit
import CoreImage

/// Player em tela cheia: só abre quando a pessoa pede (capa no módulo Mídia, Recanto ou ⌥⌘P). Esc ou o Mission Control fecham.
final class FullscreenPlayer {
    static let shared = FullscreenPlayer()
    private var window: NSWindow?
    private var previous: NSRunningApplication?
    var isShown: Bool { window != nil }
    var number: Int? { window?.windowNumber }
    var textView: NSTextView? { window?.firstResponder as? NSTextView }

    func toggle() { isShown ? hide() : show() }

    func show() {
        guard window == nil else { return }
        previous = NSWorkspace.shared.frontmostApplication
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NotchGeometry.current().screen
        let w = FullscreenWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.backgroundColor = .black
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)     // cobre a barra de menus; o notch segue por cima
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        w.animationBehavior = .none
        w.contentView = NSHostingView(rootView: FullscreenPlayerView())
        w.setFrame(screen.frame, display: true)
        w.alphaValue = 0
        window = w
        if CommandLine.arguments.contains("--behind") {       // teste: atrás das janelas, sem roubar o foco
            w.level = .normal; w.alphaValue = 1; w.orderBack(nil)
            print("janela", w.windowNumber); fflush(stdout)
            return
        }
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.35; w.animator().alphaValue = 1 }
        MissionControl.shared.watch(opened: { [weak self] in self?.leave() }, closed: { [weak self] in
            // fechou sem escolher nada: o app de antes volta para a frente
            if NSApp.isActive { self?.previous?.activate() }
            self?.previous = nil
        })
    }
    /// O Mission Control abriu: sai da frente sem mexer no foco, que o fecharia.
    private func leave() { if let w = window { window = nil; fade(w, 0.12) } }

    func hide() {
        guard let w = window else { return }
        window = nil; MissionControl.shared.stop(); fade(w, 0.25)
        previous?.activate(); previous = nil
    }
    private func fade(_ w: NSWindow, _ d: Double) {
        NSAnimationContext.runAnimationGroup({ $0.duration = d; w.animator().alphaValue = 0 }) { w.orderOut(nil); w.contentView = nil }
    }
}

private final class FullscreenWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
    override func cancelOperation(_ sender: Any?) { escape() }
    /// Esc fecha antes a correção da letra; com mudanças por salvar, só tira o cursor do verso.
    private func escape() {
        let e = LyricsEditor.shared
        if !e.active { FullscreenPlayer.shared.hide() } else if e.changed { makeFirstResponder(nil) } else { withAnimation(Anim.tab) { e.close() } }
    }
    override func keyDown(with e: NSEvent) {
        let p = NowPlayingService.shared
        if LyricsEditor.shared.active, (123...126).contains(e.keyCode) { return }       // corrigindo a letra: seta não troca de música
        switch e.keyCode {
        case 53: escape()
        case 49: p.send("toggle")
        case 123: p.send("previous")
        case 124: p.send("next")
        case 126: AudioOutput.shared.setVolume(AudioOutput.shared.volume + 1 / 16)
        case 125: AudioOutput.shared.setVolume(AudioOutput.shared.volume - 1 / 16)
        default: super.keyDown(with: e)
        }
    }
}

/// Fundo desfocado: calculado uma vez por capa, em miniatura e fora da main (nada de blur ao vivo).
private final class Backdrop: ObservableObject {
    @Published var image: NSImage?
    private var token = 0
    func update(_ art: NSImage?) {
        token += 1; let t = token
        guard let art, let tiff = art.tiffRepresentation else { withAnimation(.easeInOut(duration: 0.6)) { image = nil }; return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let ci = CIImage(data: tiff) else { return }
            let s = 160 / max(ci.extent.width, 1)
            let small = ci.transformed(by: .init(scaleX: s, y: s))
            let out = small.clampedToExtent().applyingGaussianBlur(sigma: 16)
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35, kCIInputBrightnessKey: -0.05])
                .cropped(to: small.extent)
            guard let cg = CIContext().createCGImage(out, from: small.extent) else { return }
            let img = NSImage(cgImage: cg, size: small.extent.size)
            DispatchQueue.main.async { guard t == self.token else { return }; withAnimation(.easeInOut(duration: 0.8)) { self.image = img } }
        }
    }
}

struct FullscreenPlayerView: View {
    enum Side: String, CaseIterable { case lyrics, queue, output, artist
        var icon: String { switch self { case .lyrics: "quote.bubble"; case .queue: "list.bullet"; case .output: "airplay.audio"; case .artist: "music.microphone" } }
        var title: String { switch self { case .lyrics: L("Letra"); case .queue: L("A seguir"); case .output: L("Saída de som"); case .artist: L("Artista") } }
    }
    @ObservedObject private var p = NowPlayingService.shared
    @ObservedObject private var out = AudioOutput.shared
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var motion = MotionCover.shared
    @ObservedObject private var lyrics = LyricsService.shared
    @StateObject private var backdrop = Backdrop()
    /// A última busca terminou sem letra. Enquanto procura a próxima, vale a resposta anterior, para a tela não ir e voltar.
    @LState private var noLyrics = false
    @ObservedObject private var follow = LyricFollower.shared
    @ObservedObject private var editor = LyricsEditor.shared
    @AppStorage("fullscreenSide") private var sideID = "lyrics"
    @Namespace private var ns
    private var side: Side? { Side(rawValue: sideID) }
    /// Sem nada para mostrar ao lado, a capa e os controles ficam no meio da tela.
    private var centered: Bool { !editor.active && (side == nil || (side == .lyrics && noLyrics)) }
    private func checkLyrics() {
        let gone = !lyrics.available && prefs.onlineLyrics && follow.shown == nil && follow.draft.isEmpty
        guard !lyrics.loading, gone != noLyrics else { return }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.9)) { noLyrics = gone }
    }

    var body: some View {
        GeometryReader { g in
            let art = min(g.size.height, g.size.width * 0.66)
            ZStack(alignment: .topLeading) {
                background(g.size, art: g.size.height)
                let w = min(560, art * 0.62)
                controls.frame(width: w)
                    .padding(.leading, centered ? (g.size.width - w) / 2 : g.size.width * 0.105).padding(.bottom, g.size.height * 0.1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                if !prefs.motionAsked, p.hasTrack { motionOffer.padding(.leading, 58).padding(.top, 46) }
                clock.frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 58).padding(.top, 46)
                if editor.active {
                    LyricsEditorView()
                        .frame(width: min(600, g.size.width * 0.4))
                        .padding(.top, 92).padding(.bottom, 44).padding(.trailing, 58)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        .transition(.opacity.combined(with: .offset(x: 24)))
                } else if let side, !centered {
                    sidePanel(side)
                        .frame(width: min(430, g.size.width * 0.3))
                        .frame(maxHeight: .infinity)
                        .padding(.top, 92).padding(.bottom, 118).padding(.trailing, 58)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .transition(.opacity.combined(with: .offset(x: 24)))
                }
                HStack {
                    round("arrow.down.right.and.arrow.up.left", L("Sair da tela cheia (Esc)")) { FullscreenPlayer.shared.hide() }
                    Spacer()
                    if side == .lyrics, noLyrics, !lyrics.loading, p.hasTrack, !editor.active {
                        if lyrics.declined { AllowLyricsButton(size: 13).padding(.trailing, 8) }
                        else { Text(follow.listening ? L("Beta · criando a letra para a próxima vez") : L("Sem letra para esta música.")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.55)).padding(.trailing, 8).transition(.opacity) }
                        PasteLyricsButton(size: 13).padding(.trailing, 8)
                    }
                    if !editor.active { tabs }
                }
                .padding(.horizontal, 58).padding(.bottom, 44)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .ignoresSafeArea()
        .onAppear { backdrop.update(p.artwork) }
        .onAppear { noLyrics = !lyrics.loading && !lyrics.available && prefs.onlineLyrics && follow.shown == nil && follow.draft.isEmpty }
        .onChange(of: lyrics.loading) { checkLyrics() }
        .onChange(of: lyrics.available) { checkLyrics() }
        .onChange(of: follow.shown == nil && follow.draft.isEmpty) { checkLyrics() }
        .onChange(of: prefs.onlineLyrics) { checkLyrics() }
        .onReceive(p.$artwork) { backdrop.update($0) }
        .onAppear { motion.update() }
        .onDisappear { motion.stop() }
        .onReceive(NotificationCenter.default.publisher(for: .nfPlayback)) { _ in motion.update() }
        .onChange(of: prefs.motionCover) { motion.update() }
    }

    private func background(_ size: CGSize, art h: CGFloat) -> some View {
        let x = centered ? (size.width - h * 1.02) / 2 : 0
        // no meio, a capa aparece quase inteira e some só nas bordas
        let fade = LinearGradient(stops: centered
            ? [.init(color: .clear, location: 0), .init(color: .black, location: 0.07), .init(color: .black, location: 0.93), .init(color: .black.opacity(0.5), location: 0.965), .init(color: .clear, location: 1)]
            : [.init(color: .black, location: 0), .init(color: .black, location: 0.2), .init(color: .black, location: 0.55), .init(color: .black.opacity(0.45), location: 0.8), .init(color: .clear, location: 1)],
            startPoint: .leading, endPoint: .trailing)
        return ZStack(alignment: .leading) {
            Color.black
            if let b = backdrop.image {
                Image(nsImage: b).resizable().interpolation(.high).scaledToFill()
                    .frame(width: size.width, height: size.height).clipped().opacity(0.75).transition(.opacity)
            } else {
                LinearGradient(colors: [p.artworkColor.opacity(0.35), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            if let a = p.artwork {
                Image(nsImage: a).resizable().interpolation(.high).scaledToFill()
                    .frame(width: h * 1.02, height: h).clipped()
                    .mask(fade).offset(x: x)
                    .id(ObjectIdentifier(a)).transition(.opacity)
            }
            if let f = motion.file, p.hasTrack {
                MotionCoverView(file: f, playing: p.isPlaying || CommandLine.arguments.contains("--motion-album"), centered: centered).frame(width: h * 1.02, height: h).offset(x: x).id(f).transition(.opacity)
                // o desenho muda o tempo todo atrás dos controles
                LinearGradient(stops: [.init(color: .clear, location: 0.42), .init(color: .black.opacity(0.62), location: 0.78)], startPoint: .top, endPoint: .bottom)
            }
            // legibilidade: base e direita mais escuras
            LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.25),
                                   .init(color: .clear, location: 0.45), .init(color: .black.opacity(0.72), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [.clear, .black.opacity(0.42)], startPoint: UnitPoint(x: 0.5, y: 0.5), endPoint: .trailing).opacity(centered ? 0 : 1)
        }
        .animation(.easeInOut(duration: 0.6), value: p.artwork)
    }

    private var motionOffer: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles.rectangle.stack").font(.system(size: 17))
            VStack(alignment: .leading, spacing: 1) {
                Text(L("Usar capas animadas?")).font(.system(size: 13, weight: .semibold))
                Text(L("Vêm do Apple Music e servem para qualquer player.")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
            }
            Button { withAnimation(Anim.tab) { prefs.motionCover = true } } label: {
                Text(L("Ativar")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(.white))
            }
            Button { withAnimation(Anim.tab) { prefs.motionAsked = true } } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.7)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                .accessibilityLabel(L("Agora não"))
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Capsule().fill(.black.opacity(0.55)))
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Marquee(text: p.hasTrack ? p.title : L("Nada tocando"), size: 28, weight: .bold, color: .white)
                Marquee(text: p.hasTrack ? p.artist : L("Dê play em qualquer app"), size: 21, weight: .regular, color: .white.withAlphaComponent(0.7))
            }
            SeekBar(height: 7, timesBelow: true, fontSize: 13)
            HStack {
                plain("shuffle", 19, 0.75, L("Aleatório")) { p.send("shuffle") }
                Spacer()
                plain("backward.fill", 34, 1, L("Anterior")) { p.send("previous") }
                Spacer()
                plain(p.isPlaying ? "pause.fill" : "play.fill", 50, 1, p.isPlaying ? L("Pausar") : L("Tocar")) { p.send("toggle") }.frame(width: 64)
                Spacer()
                plain("forward.fill", 34, 1, L("Próxima")) { p.send("next") }
                Spacer()
                plain("repeat", 19, 0.75, L("Repetir")) { p.send("repeat") }
            }
            .frame(height: 60)
            .disabled(!p.hasTrack).opacity(p.hasTrack ? 1 : 0.4)
            HStack(spacing: 14) {
                Image(systemName: "speaker.fill").font(.system(size: 13))
                LevelSlider(value: out.volume) { out.setVolume($0) }.frame(height: 18)
                Image(systemName: "speaker.wave.3.fill").font(.system(size: 13))
            }
            .foregroundStyle(.white.opacity(0.7))
            .opacity(out.canSetVolume ? 1 : 0.3).disabled(!out.canSetVolume)
        }
        .shadow(color: .black.opacity(0.35), radius: 10)
    }

    private var clock: some View {
        TimelineView(.everyMinute) { c in
            HStack(spacing: 9) {
                Text(c.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(.white)
                Text(c.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).foregroundStyle(.white.opacity(0.65))
            }
            .font(.system(size: 17, weight: .semibold))
        }
    }

    @ViewBuilder private func sidePanel(_ s: Side) -> some View {
        switch s {
        case .lyrics: BigLyrics()
        case .queue: card(L("A seguir")) { QueueList(large: true) }
        case .output: card(L("Saída de som")) { OutputList(large: true) }
        case .artist: ArtistPanel()
        }
    }
    private func card<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
            c().frame(maxHeight: .infinity)
        }
        .padding(20).background(PanelBack())
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(Side.allCases, id: \.self) { s in
                let on = s == side
                Button { withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { sideID = on ? "" : s.rawValue } } label: {
                    Image(systemName: s.icon).font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(on ? .black : .white.opacity(0.85)).frame(width: 42, height: 42)
                        .background { if on { Circle().fill(.white).matchedGeometryEffect(id: "tab", in: ns) } }
                        .contentShape(Circle())
                }
                .buttonStyle(PressScaleStyle()).help(s.title).accessibilityLabel(s.title)
            }
        }
        .padding(5).background(Capsule().fill(.white.opacity(0.15))).overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
    }
    private func round(_ i: String, _ h: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Image(systemName: i).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 52, height: 52)
                .background(Circle().fill(.white.opacity(0.15))).overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.8)).contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle()).help(h).accessibilityLabel(h)
    }
    private func plain(_ i: String, _ s: CGFloat, _ o: Double, _ h: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: i).font(.system(size: s)).foregroundStyle(.white.opacity(o)).contentShape(Rectangle()) }
            .buttonStyle(PressScaleStyle()).help(h).accessibilityLabel(h)
    }
}

struct PanelBack: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 30, style: .continuous).fill(.black.opacity(0.34))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.8))
    }
}

struct LevelSlider: View {
    let value: Double
    let set: (Double) -> Void
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: g.size.width * min(max(value, 0), 1))
            }
            .frame(height: 5).frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(min(max($0.location.x / g.size.width, 0), 1)) })
        }
        .accessibilityElement().accessibilityLabel("Volume").accessibilityValue("\(Int(value * 100))%")
        .accessibilityAdjustableAction { set(value + ($0 == .increment ? 0.0625 : -0.0625)) }
    }
}

/// Letra grande: a linha atual fica no terço de cima; clicar numa linha leva a música até ela.
private struct BigLyrics: View {
    @ObservedObject private var lyrics = LyricsService.shared
    @ObservedObject private var p = NowPlayingService.shared
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var follow = LyricFollower.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if lyrics.available || follow.shown != nil || !follow.draft.isEmpty { FollowNote(size: 13) }
            text
        }
    }
    @ViewBuilder private var text: some View {
        if !lyrics.synced, let s = follow.shown {
            Lines(lines: s.lines, current: s.current).equatable()
        } else if !lyrics.available, !follow.draft.isEmpty {
            DraftLines(lines: follow.draft, size: 21, bottom: 170).mask(Self.fade)
        } else if !lyrics.available {
            PanelEmpty(icon: "quote.bubble", text: !prefs.onlineLyrics ? L("A busca de letras está desligada em Ajustes › Privacidade.") : (lyrics.loading ? L("Procurando a letra…") : follow.listening ? L("Beta · criando a letra para a próxima vez") : L("Sem letra para esta música.")), size: 16)
        } else if lyrics.synced {
            TimelineView(.periodic(from: .now, by: p.isPlaying ? 0.2 : 3600)) { c in
                Lines(lines: lyrics.lines, current: lyrics.index(at: p.position(at: c.date) + 0.15) ?? -1).equatable()
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { _, l in
                        Text(l.text.isEmpty ? " " : l.text).font(.system(size: 21, weight: .semibold)).foregroundStyle(.white.opacity(0.88))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 30)
            }
            .scrollIndicators(.never).mask(Self.fade)
        }
    }
    static let fade = LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                             .init(color: .black, location: 0.82), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
    private struct Lines: View, Equatable {
        let lines: [LyricLine]; let current: Int
        static func == (a: Self, b: Self) -> Bool { a.current == b.current && a.lines == b.lines }
        var body: some View {
            ScrollViewReader { r in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                            Text(l.text.isEmpty ? "♪" : l.text).font(.system(size: 28, weight: .bold)).italic(l.guessed)
                                .foregroundStyle(.white.opacity(i == current ? (l.guessed ? 0.8 : 1) : (i < current ? 0.28 : 0.42)))
                                .scaleEffect(i == current ? 1 : 0.94, anchor: .leading)
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).id(i)
                                .onTapGesture { if let t = l.time { NowPlayingService.shared.seek(to: t) } }
                        }
                    }
                    .padding(.vertical, 220)
                }
                .scrollIndicators(.never).mask(BigLyrics.fade)
                .onAppear { r.scrollTo(max(current, 0), anchor: UnitPoint(x: 0, y: 0.35)) }
                .onChange(of: current) { _, c in
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.88)) { r.scrollTo(max(c, 0), anchor: UnitPoint(x: 0, y: 0.35)) }
                }
                .animation(.easeOut(duration: 0.3), value: current)
            }
        }
    }
}

private struct ArtistPanel: View {
    @ObservedObject private var s = ArtistService.shared
    @ObservedObject private var p = NowPlayingService.shared
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        Group {
            if !prefs.onlineArtist {
                VStack(spacing: 14) {
                    Image(systemName: "music.microphone").font(.system(size: 34)).foregroundStyle(.white.opacity(0.6))
                    Text(L("Sobre o artista")).font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                    Text(L("No Spotify, as músicas e os álbuns vêm da página pública do artista, sem login. Nos outros players, da busca do iTunes, que recebe só o nome dele."))
                        .font(.system(size: 14)).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center)
                    GlassCapsuleButton(tint: .white.opacity(0.25)) { prefs.onlineArtist = true; load() } label: {
                        Text(L("Ativar")).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 24).padding(.vertical, 9)
                    }
                }
                .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if s.loading { ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if s.songs.isEmpty { PanelEmpty(icon: "music.microphone", text: L("Nada encontrado sobre \(p.artist.isEmpty ? L("este artista") : p.artist)."), size: 15) }
            else { list }
        }
        .background(PanelBack())
        .onAppear { load() }
        .onChange(of: p.artist) { load() }
        .onChange(of: p.sourceBundleID) { load() }
    }
    private func load() { s.load(p.artist, from: QueueService.testBundle ?? p.sourceBundleID) }
    private var list: some View {
        ScrollView {
            header
            VStack(alignment: .leading, spacing: 14) {
                Text(L("Mais ouvidas")).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                ForEach(s.songs) { i in
                    Button { s.play(i, album: false) } label: {
                        HStack(spacing: 12) {
                            art(i, 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(i.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                                Text(i.detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                            if i.title.localizedCaseInsensitiveCompare(p.title) == .orderedSame { Image(systemName: "speaker.wave.2.fill").foregroundStyle(.white) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(s.hint)
                }
                if !s.albums.isEmpty {
                    Text(L("Álbuns")).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).padding(.top, 4)
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(s.albums) { a in
                                Button { s.play(a, album: true) } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        art(a, 112)
                                        Text(a.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                        Text(a.detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                                    }
                                    .frame(width: 112, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .scrollIndicators(.never)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
    /// Foto do artista de ponta a ponta, sumindo no painel, com o nome por cima; sem foto, só o nome.
    @ViewBuilder private var header: some View {
        let names = VStack(alignment: s.photo == nil ? .center : .leading, spacing: 3) {
            Text(s.name).font(.system(size: s.photo == nil ? 26 : 34, weight: .bold)).foregroundStyle(.white)
                .lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(s.photo == nil ? .center : .leading)
            Text(s.subtitle).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.75))
        }
        if let u = s.photo {
            Color.white.opacity(0.05).frame(height: 270)
                .overlay(alignment: .top) {
                    AsyncImage(url: u, transaction: Transaction(animation: .easeOut(duration: 0.35))) { i in
                        if let i = i.image { i.resizable().scaledToFill() } else { Color.clear }
                    }
                    .frame(height: 270, alignment: .top)
                }
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.5), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottomLeading) { names.shadow(color: .black.opacity(0.55), radius: 8, y: 1).padding(.horizontal, 20).padding(.bottom, 14) }
        } else {
            names.frame(maxWidth: .infinity).padding(.top, 32).padding(.bottom, 12)
        }
    }
    private func art(_ i: ArtistSong, _ s: CGFloat) -> some View {
        AsyncImage(url: i.art) { $0.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.1) }
            .frame(width: s, height: s).clipShape(RoundedRectangle(cornerRadius: s * 0.16, style: .continuous))
    }
}
