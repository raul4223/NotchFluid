import SwiftUI
import AppKit
import ServiceManagement

/// Boas-vindas: curtas e para mexer. O próprio notch é o palco, então as escolhas aparecem nele na hora.
struct OnboardingView: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject private var prefs = Prefs.shared
    @LState private var step = CommandLine.arguments.firstIndex(of: "--step").flatMap { Int(CommandLine.arguments[$0 + 1]) } ?? 0
    private let last = 6
    private let cyan = Color(red: 0.22, green: 0.86, blue: 1)

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: vm.notchSize.height + 14)
            ZStack {
                switch step {
                case 0: Welcome(cyan: cyan).transition(.blurReplace)
                case 1: LookStep().transition(.blurReplace)
                case 2: TryStep().transition(.blurReplace)
                case 3: AgentStep().transition(.blurReplace)
                case 4: ChooseStep().transition(.blurReplace)
                case 5: PrivacyStep(cyan: cyan).transition(.blurReplace)
                default: ReadyStep(cyan: cyan).transition(.blurReplace)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer.padding(.horizontal, 40).padding(.bottom, 34)
        }
        .environment(\.colorScheme, .dark)
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(0...last, id: \.self) { i in
                    Capsule().fill(.white.opacity(i == step ? 0.95 : 0.25)).frame(width: i == step ? 18 : 6, height: 6)
                        .contentShape(Rectangle().inset(by: -5)).onTapGesture { go(i) }
                }
            }
            .accessibilityElement().accessibilityLabel("Etapa \(step + 1) de \(last + 1)")
            HStack {
                Button(step == 0 ? "Pular" : "Voltar") { step == 0 ? finish() : go(step - 1) }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                Spacer()
                Button { step == last ? finish() : go(step + 1) } label: {
                    Text(["Começar", "Ficou bom", "Continuar", "Continuar", "Continuar", "Entendi", "Abrir meu notch"][step])
                        .font(.system(size: 13.5, weight: .bold)).foregroundStyle(.black).padding(.horizontal, 20).frame(height: 34)
                        .background(Capsule().fill(.white)).contentShape(Capsule())
                }
                .buttonStyle(PressScaleStyle(scale: 0.94)).keyboardShortcut(.defaultAction)
            }
        }
    }
    private func go(_ i: Int) { Haptics.tap(); withAnimation(Anim.tab) { step = i } }
    private func finish() {
        Settings.onboardingDone = true
        vm.isPinned = false; vm.hotkeyHold = true         // não fecha antes de a pessoa passar o mouse
        withAnimation(Anim.open) { vm.tab = .home }
    }
}

private struct StepTitle: View {
    let title: String, text: String
    var body: some View {
        VStack(spacing: 5) {
            Text(title).font(.system(size: 23, weight: .bold)).foregroundStyle(.white)
            Text(text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center).frame(maxWidth: 440)
        }
    }
}

private struct Welcome: View {
    let cyan: Color
    @LState private var fall: CGFloat = 0
    @LState private var write: CGFloat = 0
    var body: some View {
        VStack(spacing: 8) {
            Mascot(fall: fall, color: cyan).frame(width: 440, height: 112)
            HelloShape().trim(from: 0, to: write).stroke(.white, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)).frame(width: 190, height: 80)
            StepTitle(title: "Seu notch acabou de acordar", text: "Música, arquivos, agenda e avisos num lugar que ficava vazio. Dá para conhecer tudo em um minuto.")
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.55).delay(0.35)) { fall = 1 }
            withAnimation(.timingCurve(0.45, 0.05, 0.35, 1, duration: 2.2).delay(0.7)) { write = 1 }
        }
    }
}

private struct LookStep: View {
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        VStack(spacing: 20) {
            StepTitle(title: "Deixe com a sua cara", text: "Mexa à vontade: este painel já é o seu notch, e muda na hora.")
            HStack(spacing: 10) {
                ForEach(GlassStyle.allCases) { s in
                    let on = prefs.glassStyle == s
                    Button { Haptics.tap(); prefs.glassStyle = s } label: {
                        VStack(spacing: 7) {
                            GlassSample(style: s).frame(width: 112, height: 50)
                            Text(s.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(on ? 1 : 0.6))
                        }
                        .padding(9).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(on ? 0.16 : 0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(on ? 0.6 : 0), lineWidth: 1.2)).contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle(scale: 0.95))
                }
            }
            HStack(spacing: 12) {
                ForEach(NotchPalette.presets) { p in PaletteSwatch(palette: p, selected: prefs.paletteID == p.id) { Haptics.tap(); prefs.paletteID = p.id } }
            }
            HStack(spacing: 12) {
                Text(prefs.glassStyle == .dynamic ? "Mais vidro" : "Sólido")
                if prefs.glassStyle == .dynamic { Slider(value: $prefs.glassDepth, in: 0...1) } else { Slider(value: $prefs.transparency, in: 0...1) }
                Text(prefs.glassStyle == .dynamic ? "Mais preto" : "Transparente")
            }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6)).frame(width: 380)
        }
    }
}

/// Miniatura de cada estilo de vidro sobre um fundo colorido.
struct GlassSample: View {
    let style: GlassStyle
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.25, green: 0.45, blue: 1), Color(red: 0.75, green: 0.35, blue: 0.9), Color(red: 1, green: 0.6, blue: 0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)
            UnevenRoundedRectangle(bottomLeadingRadius: 13, bottomTrailingRadius: 13, style: .continuous)
                .fill(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)).padding(.horizontal, 13).padding(.bottom, 10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
    private var stops: [Gradient.Stop] {
        switch style {
        case .dynamic: [.init(color: .black, location: 0.35), .init(color: .black.opacity(0.75), location: 0.6), .init(color: .black.opacity(0.1), location: 1)]
        case .clear: [.init(color: .black, location: 0), .init(color: .black.opacity(0.35), location: 0.35), .init(color: .black.opacity(0.25), location: 1)]
        case .frosted: [.init(color: .black, location: 0), .init(color: Color(white: 0.35).opacity(0.85), location: 0.4), .init(color: Color(white: 0.45).opacity(0.8), location: 1)]
        }
    }
}

/// Palco: um notch em miniatura que mostra cada aviso ao tocar no botão.
private struct TryStep: View {
    @EnvironmentObject private var vm: NotchViewModel
    @LState private var pick = CommandLine.arguments.firstIndex(of: "--pick").flatMap { Int(CommandLine.arguments[$0 + 1]) } ?? 0      // teste
    @LState private var level = 0.5
    private var items: [(String, String, NotchAlert?)] {
        [("Volume", "speaker.wave.2.fill", .level(.volume, value: level, muted: false)),
         ("Bateria", "airpods.pro", .battery(name: "AirPods Pro", icon: "airpods.pro", percent: 100, detail: "Carga completa", low: false, product: 0x2024)),
         ("Download", "arrow.down.circle.fill", .info(icon: "arrow.down.circle.fill", colorHex: "5AA6FF", title: "Apresentação.pdf", detail: "12,4 MB · Downloads")),
         ("Mensagem", "message.fill", .info(icon: "message.fill", colorHex: "3DDB6B", title: "Ana", detail: "Vamos almoçar amanhã?")),
         ("Música", "music.note", nil)]
    }
    var body: some View {
        let a = items[pick].2
        VStack(spacing: 16) {
            StepTitle(title: "O que importa, sem sair do lugar", text: "Toque em cada um para ver como aparece no notch.")
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(LinearGradient(colors: [Color(red: 0.13, green: 0.3, blue: 0.95), Color(red: 0.45, green: 0.3, blue: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing))
                VStack(spacing: 6) {
                    Color.clear.frame(height: 20)
                    if let a { AlertContent(alert: a).id(pick).transition(.blurReplace) }
                    else {
                        HStack(spacing: 11) {
                            Image(systemName: "music.note").font(.system(size: 18)).foregroundStyle(.white).frame(width: 40, height: 40)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LinearGradient(colors: [.pink, .orange], startPoint: .top, endPoint: .bottom)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Sua música").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                                Text("Letra, fila e tela cheia com ⌥⌘P").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                            }
                            Spacer()
                            Image(systemName: "backward.fill"); Image(systemName: "pause.fill").font(.system(size: 18)); Image(systemName: "forward.fill")
                        }
                        .foregroundStyle(.white).padding(.horizontal, 24).id(pick).transition(.blurReplace)
                    }
                }
                .padding(.bottom, 14).frame(width: a?.isLevel == true ? 300 : 390)
                .background(UnevenRoundedRectangle(bottomLeadingRadius: 28, bottomTrailingRadius: 28, style: .continuous).fill(.black))
            }
            .frame(width: 500, height: 124).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            HStack(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                    Button {
                        Haptics.tap()
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { if i == 0 && pick == 0 { level = level > 0.85 ? 0.25 : level + 0.1875 }; pick = i }
                    } label: {
                        Label(it.0, systemImage: it.1).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(i == pick ? 1 : 0.65))
                            .padding(.horizontal, 12).frame(height: 30).background(Capsule().fill(.white.opacity(i == pick ? 0.22 : 0.08))).contentShape(Capsule())
                    }
                    .buttonStyle(PressScaleStyle(scale: 0.93))
                }
            }
        }
    }
}

/// Demonstração: a pessoa responde a um agente de mentira e vê o efeito.
private struct AgentStep: View {
    @ObservedObject private var prefs = Prefs.shared
    @LState private var answer: String?
    private let orange = AgentKind.claude.color
    var body: some View {
        VStack(spacing: 13) {
            StepTitle(title: "Responda seus agentes direto do notch", text: "O Claude perguntou algo? Escolha aqui, sem voltar para o app nem para o terminal. Experimente:")
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    AgentLogo(kind: .claude, size: 18)
                    Text(answer == nil ? "Claude pergunta" : "Claude").font(.system(size: 12, weight: .semibold)).foregroundStyle(orange)
                    Text("meu-site").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                if let answer {
                    Label("Combinado, vou de \(answer.lowercased()).", systemImage: "checkmark.circle.fill").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading).transition(.blurReplace)
                } else {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Qual estilo você prefere para a página inicial?").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
                        HStack(spacing: 7) { option("Minimalista", "Poucos elementos, muito espaço"); option("Colorido", "Fotos grandes e cores fortes") }
                    }
                    .transition(.blurReplace)
                }
            }
            .padding(15).frame(width: 480, height: 128, alignment: .top).background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.black.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(orange.opacity(0.35), lineWidth: 1))
            HStack(spacing: 12) {
                HStack(spacing: -4) { ForEach(AgentKind.allCases) { AgentLogo(kind: $0, size: 16).padding(4).background(Circle().fill(Color(white: 0.16))) } }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Ativar respostas pelo notch").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text("Integração local com o Claude Code, reversível.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                Toggle("Ativar respostas pelo notch", isOn: $prefs.agentReply).toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            .padding(.horizontal, 14).frame(width: 480, height: 46).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.07)))
        }
    }
    private func option(_ t: String, _ d: String) -> some View {
        Button { Haptics.tap(); withAnimation(Anim.tab) { answer = t } } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(t).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Text(d).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 11).frame(maxWidth: .infinity, alignment: .leading).frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.13))).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.96))
    }
}

private struct ChooseStep: View {
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var cal = CalendarService.shared
    var body: some View {
        VStack(spacing: 13) {
            StepTitle(title: "Você decide o que ligar", text: "O macOS pede sua permissão em cada um. Tudo é opcional e dá para mudar depois nos Ajustes.")
            VStack(spacing: 6) {
                row("calendar", NotchModule.calendar.color, "Calendário", "Seus eventos do dia, da semana e do mês",
                    Binding(get: { cal.authorized }, set: { if $0 { cal.requestIfNeeded(force: true) } }))
                row("arrow.down.circle.fill", .nfBlue, "Downloads", "Avisa quando um arquivo termina de baixar", $prefs.alertDownloads)
                row("message.fill", BatteryColor.ok, "Mensagens (beta)", "Ler e responder pelo notch; usa a Acessibilidade", ax($prefs.alertMessages))
                row("speaker.wave.2.fill", .white, "Volume e brilho só no notch", "Esconde o indicador do macOS; usa a Acessibilidade", ax($prefs.replaceSystemHUD))
            }
            .frame(width: 470)
        }
    }
    private func ax(_ b: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { b.wrappedValue }, set: { b.wrappedValue = $0; if $0 && !Accessibility.granted { Accessibility.request() } })
    }
    private func row(_ i: String, _ c: Color, _ t: String, _ d: String, _ b: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: i).font(.system(size: 15)).foregroundStyle(c).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(d).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            Toggle(t, isOn: b).toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        .padding(.horizontal, 14).frame(height: 45).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.07)))
    }
}

private struct PrivacyStep: View {
    let cyan: Color
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: "lock.shield.fill").font(.system(size: 36)).foregroundStyle(cyan).shadow(color: cyan.opacity(0.5), radius: 12)
            StepTitle(title: "O que é seu fica no seu Mac", text: "O NotchFluid roda só aqui. Não tem conta, servidor, anúncio nem rastreamento, e o código é aberto para qualquer um conferir.")
            HStack(alignment: .top, spacing: 10) {
                fact("internaldrive.fill", "Nada é enviado", "Notas, arquivos, agenda, mensagens e câmera nunca saem do Mac")
                fact("eye.slash.fill", "Nada é gravado", "O som e a câmera só são usados na hora, sem guardar")
                fact("hand.raised.fill", "Você no controle", "Cada permissão pode ser desligada quando quiser")
            }
            .frame(width: 520)
            HStack(spacing: 8) {
                Toggle("Buscar letras", isOn: $prefs.onlineLyrics).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                Text("Buscar letras na LRCLIB. Envia só os dados da música (título, artista, álbum e duração).")
                    .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 480)
            HStack(spacing: 8) {
                Toggle("Listas e capas animadas", isOn: Binding(get: { prefs.onlineQueue && prefs.motionCover }, set: { prefs.onlineQueue = $0; prefs.motionCover = $0 }))
                    .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                Text("Mostrar a lista do Spotify e do YouTube e as capas animadas do Apple Music. Lê páginas públicas, sem login.")
                    .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 480)
        }
    }
    private func fact(_ i: String, _ t: String, _ d: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: i).font(.system(size: 17)).foregroundStyle(.white).frame(height: 22)
            Text(t).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
            Text(d).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(11).frame(maxWidth: .infinity, minHeight: 108, alignment: .top).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.07)))
    }
}

private struct ReadyStep: View {
    let cyan: Color
    @LState private var login = SMAppService.mainApp.status == .enabled
    var body: some View {
        VStack(spacing: 16) {
            Mascot(color: cyan).frame(width: 360, height: 88)
            StepTitle(title: "Pronto. É só chegar perto", text: "Leve o mouse até o notch ou clique nele. No Recanto, o lápis abre a galeria de widgets.")
            HStack(spacing: 10) {
                key("⌥⌘H", "Recanto"); key("⌥⌘M", "Mídia"); key("⌥⌘P", "Tela cheia"); key("⌥⌘A", "Calendário"); key("⌥⌘B", "Bandeja")
            }
            Toggle("Abrir o NotchFluid ao ligar o Mac", isOn: $login).toggleStyle(.switch).controlSize(.small)
                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                .onChange(of: login) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { login = SMAppService.mainApp.status == .enabled }
                }
        }
    }
    private func key(_ k: String, _ t: String) -> some View {
        VStack(spacing: 5) {
            Text(k).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(.white).padding(.horizontal, 10).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(0.13)))
            Text(t).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
        }
    }
}
