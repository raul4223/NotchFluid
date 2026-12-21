import SwiftUI

/// Só o CONTEÚDO do notch. A bolha (fundo, vidro, borda, máscara e física de slime) é desenhada pelo
/// `BlobView` em Core Animation, que também recorta este conteúdo quadro a quadro — por isso nada aqui
/// anima tamanho nem recorta: o conteúdo é diagramado direto no tamanho final e a bolha o revela.
struct NotchRootView: View {
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let t = vm.contentTarget
        VStack(spacing: 0) {
            content
                .padding(.horizontal, vm.displayOpen ? 34 : 0)
                .frame(width: t.w, height: t.h, alignment: .top)
            Spacer(minLength: 0)
        }
        .frame(width: NotchMetrics.panelSize.width, height: NotchMetrics.panelSize.height, alignment: .top)
    }

    @ViewBuilder private var content: some View {
        if !vm.displayOpen {
            ClosedNotchView()
        } else if vm.tab == .onboarding {
            OnboardingView()
        } else if vm.tab == .drop {
            DropView()
        } else {
            VStack(spacing: 10) {
                HeaderBar()
                ZStack {
                    switch vm.tab {
                    case .home: HomeView().transition(.blurReplace)
                    case .tray: TrayView().transition(.blurReplace)
                    case .grid: ModuleGridView().transition(.blurReplace)
                    default: ModuleView(tab: vm.tab).id(vm.tab).transition(.blurReplace)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(Anim.tab, value: vm.tab)
                .overlay(alignment: .top) { AgentToastPill() }
                .overlay(alignment: .top) { AlertPill() }
            }
            .padding(.top, 4).padding(.bottom, 18)
        }
    }
}
