import SwiftUI

/// Corrigir a letra que o app fez, na tela cheia: cada verso com o seu tempo, que toca aquele trecho ao clicar.
struct LyricsEditorView: View {
    @ObservedObject private var e = LyricsEditor.shared
    @ObservedObject private var lyrics = LyricsService.shared
    @ObservedObject private var p = NowPlayingService.shared
    @FocusState private var focus: Int?
    /// O verso escolhido mostra as ações; continua escolhido quando o cursor sai para um botão.
    @LState private var chosen: Int?
    @LState private var current: Int?
    @LState private var leaving = false
    private let clock = Timer.publish(every: 0.3, on: .main, in: .common).autoconnect()
    private var playing: Bool { lyrics.isPlaying(e.track) }

    var body: some View {
        Group { if e.pasting { PasteLyricsView() } else { verses } }
            .background(PanelBack()).clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .environment(\.colorScheme, .dark)
    }
    private var verses: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 12)
            list
            if e.similar != nil { similar.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(Anim.tab, value: e.similar == nil)
        .onReceive(clock) { _ in follow() }
        .onChange(of: focus) { _, f in
            if let f {
                chosen = f
                // vindo do teclado, o verso chega todo selecionado e a primeira tecla o apagaria: cursor no fim
                DispatchQueue.main.async {
                    if let t = FullscreenPlayer.shared.textView, t.selectedRange().length == (t.string as NSString).length { t.setSelectedRange(NSRange(location: t.selectedRange().length, length: 0)) }
                }
            }
            e.commit()
        }
    }
    private func follow() {
        let t = p.position() + 0.15, c = playing ? e.rows.last { $0.time <= t }?.id : nil
        if c != current { current = c }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(L("Corrigir a letra")).font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                Spacer()
                if leaving {
                    Text(L("Descartar as mudanças?")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                    pill(L("Descartar"), .red.opacity(0.75)) { withAnimation(Anim.tab) { e.close() } }
                    pill(L("Continuar"), .white.opacity(0.16)) { leaving = false }
                } else {
                    if e.undo != nil { pill(L("Desfazer"), .white.opacity(0.16)) { e.undoLast() } }
                    pill(L("Cancelar"), .white.opacity(0.16)) { if e.changed { leaving = true } else { withAnimation(Anim.tab) { e.close() } } }
                    pill(L("Salvar"), .white, dark: true) { withAnimation(Anim.tab) { e.save() } }.disabled(!e.canSave).opacity(e.canSave ? 1 : 0.4)
                }
            }
            HStack(spacing: 12) {
                Text(playing ? L("Clique no tempo para ouvir o verso.") : L("Letra de \(e.title). Toque essa música para ouvir os versos.")).foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 0)
                Button { withAnimation(Anim.tab) { e.pasteInstead() } } label: { Text("\(Image(systemName: "doc.on.clipboard")) \(L("Colar a letra completa"))").underline().foregroundStyle(.white.opacity(0.75)).fixedSize() }.buttonStyle(.plain)
            }
            .font(.system(size: 13))
        }
    }

    private var list: some View {
        ScrollViewReader { r in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(e.rows) { x in
                        EditorRow(row: x, chosen: chosen == x.id, current: current == x.id, last: e.isLast(x.id), playable: playing, focus: $focus).id(x.id)
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 20)
            }
            .scrollIndicators(.automatic)
            .onAppear {
                follow()
                if let c = current { DispatchQueue.main.async { r.scrollTo(c, anchor: .center) } }
            }
        }
    }

    private var similar: some View {
        let s = e.similar ?? .init(text: "", rows: []), n = s.rows.filter(\.on).count
        return VStack(alignment: .leading, spacing: 10) {
            Text(L("Versos parecidos. Trocar também por “\(s.text)”?")).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(s.rows.enumerated()), id: \.element.id) { i, x in
                        Toggle(isOn: Binding(get: { x.on }, set: { e.similar?.rows[i].on = $0 })) {
                            Text(e.text(x.id)).font(.system(size: 14)).foregroundStyle(.white.opacity(0.85))
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: min(CGFloat(s.rows.count) * 24, 144)).scrollBounceBehavior(.basedOnSize)
            HStack(spacing: 10) {
                pill(n == 1 ? L("Trocar 1 verso") : L("Trocar \(n) versos"), .white, dark: true) { withAnimation(Anim.tab) { e.fixSimilar() } }.disabled(n == 0).opacity(n == 0 ? 0.4 : 1)
                pill(L("Só este"), .white.opacity(0.16)) { withAnimation(Anim.tab) { e.skipSimilar() } }
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.black.opacity(0.45))
    }

}

private func pill(_ t: String, _ c: Color, dark: Bool = false, _ f: @escaping () -> Void) -> some View {
    Button(action: f) {
        Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(dark ? .black : .white)
            .padding(.horizontal, 14).padding(.vertical, 7).background(Capsule().fill(c)).contentShape(Capsule())
    }
    .buttonStyle(PressScaleStyle())
}

/// Colar a letra inteira, já certa: o app só acha o tempo de cada verso.
private struct PasteLyricsView: View {
    @ObservedObject private var e = LyricsEditor.shared
    @ObservedObject private var prefs = Prefs.shared
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(L("Colar a letra completa")).font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                Spacer()
                pill(L("Cancelar"), .white.opacity(0.16)) { withAnimation(Anim.tab) { e.cancelPaste() } }
                pill(L("Usar esta letra"), .white, dark: true) { withAnimation(Anim.tab) { e.usePasted() } }.disabled(!e.draftReady || e.mismatch).opacity(e.draftReady && !e.mismatch ? 1 : 0.4)
            }
            Text(L("\(e.title): cole a letra com um verso por linha, na ordem da música. O app não muda as palavras, só acha o tempo de cada verso."))
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $e.draft).font(.system(size: 17, weight: .medium)).foregroundStyle(.white).lineSpacing(5)
                .scrollContentBackground(.hidden).focused($focused).padding(12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.07)))
                .overlay(alignment: .topLeading) {
                    if e.draft.isEmpty { Text(L("Cole aqui com ⌘V")).font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.3)).padding(.leading, 17).padding(.top, 12).allowsHitTesting(false) }
                }
            if e.mismatch {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("Essa letra não combina com o que o app já ouviu nesta música. Confira se é a mesma música e versão. Se usar assim mesmo, os tempos atuais serão apagados e ela será ouvida de novo."))
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
                    pill(L("Usar assim mesmo"), .white.opacity(0.16)) { withAnimation(Anim.tab) { e.usePasted(force: true) } }
                }
            } else if !prefs.lyricFollow {
                Toggle(isOn: $prefs.lyricFollow) { Text(L("Sincronizar ouvindo a música (beta)")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.8)) }.toggleStyle(.checkbox)
            } else {
                Text(L("Se a música já foi ouvida, sincroniza na hora. Senão, quando ela tocar do começo ao fim.")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(22).onAppear { DispatchQueue.main.async { focused = true } }
    }
}

private struct EditorRow: View {
    let row: LyricsEditor.Row, chosen: Bool, current: Bool, last: Bool, playable: Bool
    let focus: FocusState<Int?>.Binding
    @LState private var cursor: TextSelection?
    private var e: LyricsEditor { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Button { play() } label: {
                    Text(Self.clock(row.time)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.white.opacity(current ? 1 : 0.5)).frame(width: 40, alignment: .trailing).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!playable).help(L("Ouvir este verso")).accessibilityLabel(L("Ouvir este verso"))
                TextField("", text: Binding(get: { row.text }, set: { e.set(row.id, $0) }), selection: $cursor,
                          prompt: Text(L("Vazio: sai da letra ao salvar")).foregroundStyle(.white.opacity(0.35)), axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 18, weight: .semibold)).italic(row.guessed && !row.edited)
                    .foregroundStyle(.white.opacity(current || chosen ? 1 : 0.75))
                    .focused(focus, equals: row.id)
                    .onSubmit { focus.wrappedValue = e.after(row.id) }
            }
            if chosen {
                HStack(spacing: 14) {
                    act("scissors", L("Dividir no cursor"), off: offset == nil) {
                        if let o = offset, let n = e.split(row.id, at: o) { DispatchQueue.main.async { focus.wrappedValue = n } }
                    }
                    act("arrow.up.and.line.horizontal.and.arrow.down", L("Juntar com o de baixo"), off: last) { e.join(row.id) }
                    act("minus", L("0,5 s"), help: L("Adiantar meio segundo")) { e.shift(row.id, -0.5) }
                    act("plus", L("0,5 s"), help: L("Atrasar meio segundo")) { e.shift(row.id, 0.5) }
                    act("trash", L("Apagar")) { e.remove(row.id) }
                }
                .padding(.leading, 52)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(chosen ? 0.12 : 0)))
        .contentShape(Rectangle()).onTapGesture { focus.wrappedValue = row.id }
    }
    /// Onde dividir: só com o cursor no meio do verso.
    private var offset: Int? {
        guard case .selection(let r)? = cursor?.indices, r.lowerBound > row.text.startIndex, r.lowerBound < row.text.endIndex else { return nil }
        return row.text.distance(from: row.text.startIndex, to: r.lowerBound)
    }
    private func play() {
        let p = NowPlayingService.shared
        p.seek(to: row.time)
        if !p.isPlaying { p.send("play") }
    }
    private func act(_ icon: String, _ t: String, help: String? = nil, off: Bool = false, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Text("\(Image(systemName: icon)) \(t)").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(off ? 0.3 : 0.75)).lineLimit(1).fixedSize().contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(off).help(help ?? t).accessibilityLabel(help ?? t)
    }
    static func clock(_ t: Double) -> String { "\(Int(t) / 60):" + String(format: "%02d", Int(t) % 60) }
}
