import SwiftUI
import UniformTypeIdentifiers

struct TrayView: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject var store = TrayStore.shared
    @LState private var targeted = false

    var body: some View {
        ZStack {
            if store.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 34, weight: .light))
                    Text("Arraste arquivos até o notch").font(.system(size: 12))
                }
                .foregroundStyle(.white.opacity(0.5))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(store.items, id: \.self) { url in item(url) }
                    }
                    .padding(.horizontal, 6).padding(.vertical, 8)
                }
                .animation(Anim.open, value: store.items)
            }
            if targeted {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.nfBlue, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .overlay(Text("Solte aqui").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.nfBlue))
                .background(Color.nfBlue.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .transition(.opacity)
            }
            if !store.items.isEmpty {
                Button("Limpar") { withAnimation(Anim.open) { store.clear() } }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .bubble(Capsule(), interactive: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetCard()
        .animation(Anim.peek, value: targeted)
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            loadFileURLs(from: providers) { urls in withAnimation(Anim.open) { store.add(urls) } }
            return true
        }
        .onChange(of: targeted) { _, t in vm.isPinned = t || vm.tab == .onboarding }
    }

    func item(_ url: URL) -> some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 48, height: 48)
            Text(url.lastPathComponent).font(.system(size: 10)).foregroundStyle(.white.opacity(0.85))
                .lineLimit(1).truncationMode(.middle).frame(width: 72)
        }
        .frame(width: 76)
        .contentShape(Rectangle())
        .transition(.scale(scale: 0.5).combined(with: .opacity))
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag {
            vm.isDraggingOut = true
            return NSItemProvider(contentsOf: url) ?? NSItemProvider()
        }
        .contextMenu {
            Button("Abrir") { NSWorkspace.shared.open(url) }
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("AirDrop") { airDrop([url]) }
            Divider()
            Button("Remover") { withAnimation(Anim.open) { store.remove(url) } }
        }
    }
}
