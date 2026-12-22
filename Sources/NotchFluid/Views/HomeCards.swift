import SwiftUI

/// Dentro da galeria: mostra o widget sem pedir permissões nem abrir pastas.
private struct NFPreviewKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var nfPreview: Bool { get { self[NFPreviewKey.self] } set { self[NFPreviewKey.self] = newValue } }
}

/// Sistema: CPU, memória, bateria e disco em barras finas.
struct HomeSystemCard: View {
    @ObservedObject var s = SystemStats.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardTitle(widget: .system)
            Spacer(minLength: 4)
            line("CPU", s.cpu, "\(Int(s.cpu * 100))%", Color(red: 0.4, green: 0.8, blue: 1))
            Spacer(minLength: 4)
            line(L("Memória"), s.memory, String(format: "%.1f GB", s.memoryUsedGB), Color(red: 0.75, green: 0.55, blue: 1))
            Spacer(minLength: 4)
            if let b = s.battery { line(L("Bateria"), b, "\(Int(b * 100))%", b < 0.2 ? BatteryColor.low : BatteryColor.ok); Spacer(minLength: 4) }
            line(L("Disco livre"), s.diskFree, String(format: "%.0f GB", s.diskFreeGB), Color(red: 1, green: 0.75, blue: 0.3))
        }
        .padding(14).onAppear { s.acquire() }.onDisappear { s.release() }
    }
    private func line(_ t: String, _ v: Double, _ text: String, _ c: Color) -> some View {
        VStack(spacing: 4) {
            HStack { Text(t).foregroundStyle(.white.opacity(0.65)); Spacer(); Text(text).monospacedDigit().foregroundStyle(.white) }
                .font(.system(size: 11, weight: .semibold))
            GeometryReader { g in
                ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.1)); Capsule().fill(c).frame(width: max(5, g.size.width * min(max(v, 0), 1))) }
            }
            .frame(height: 5)
        }
    }
}

/// Baterias do Mac e dos acessórios conectados.
struct HomeBatteriesCard: View {
    @ObservedObject var b = DeviceBattery.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            CardTitle(widget: .batteries)
            ForEach(b.all.prefix(4)) { d in BatteryRow(d: d) }
            Spacer(minLength: 0)
            if b.devices.isEmpty { Text(L("Fones, teclado e mouse Bluetooth aparecem aqui ao conectar.")).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)) }
        }
        .padding(14)
    }
}

private struct BatteryRow: View {
    let d: DeviceCharge
    @LState private var over = false
    var body: some View {
        HStack(spacing: 9) {
            DeviceArtView(product: d.product, icon: d.icon, size: 30, spin: over)
            VStack(alignment: .leading, spacing: 0) {
                Text(d.name).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                if !d.detail.isEmpty { Text(d.detail).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5)) }
            }
            .lineLimit(1)
            Spacer(minLength: 2)
            Text("\(d.percent)%").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.85)).fixedSize()
            BatteryGlyph(percent: d.percent, low: d.percent <= 20 && !d.charging)
        }
        .frame(height: 27)
        .contentShape(Rectangle()).onHover { over = $0 }
    }
}

/// Downloads recentes.
struct HomeDownloadsCard: View {
    @ObservedObject var store = DownloadsStore.shared
    @Environment(\.nfPreview) private var preview
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardTitle(widget: .downloads)
            if preview {
                ForEach([L("Apresentação.pdf"), L("Foto da praia.jpg"), L("Contrato.docx"), L("Música.mp3")], id: \.self) { n in
                    HStack(spacing: 8) { GenericFileTile(ext: (n as NSString).pathExtension, size: 26); Text(n).font(.system(size: 11)).foregroundStyle(.white.opacity(0.85)); Spacer() }
                }
            } else if store.files.isEmpty { PanelEmpty(icon: "arrow.down.circle", text: L("Nenhum download recente"), size: 11) }
            else {
                ScrollView {
                    LazyVStack(spacing: 2) { ForEach(store.files.prefix(10), id: \.self) { FileRow(url: $0) } }
                }
                .scrollIndicators(.never)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .onAppear { if !preview { store.acquire() } }.onDisappear { if !preview { store.release() } }
    }
}

/// Ficar acordado: impede a tela de apagar pelo tempo escolhido.
struct HomeAwakeCard: View {
    @ObservedObject var a = AwakeModel.shared
    var body: some View {
        VStack(spacing: 8) {
            CardTitle(widget: .awake)
            Spacer(minLength: 0)
            if a.isOn {
                TimelineView(.periodic(from: .now, by: 1)) { c in
                    Text(a.label(at: c.date)).font(.system(size: 34, weight: .thin)).monospacedDigit().foregroundStyle(ClockColors.orange)
                }
                Text(a.until.map { L("Até \($0.formatted(date: .omitted, time: .shortened))") } ?? L("Até você desligar")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 0)
                GlassCapsuleButton { withAnimation(Anim.tab) { a.stop() } } label: { Text(L("Desligar")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 7) }
            } else {
                Text(L("Impede a tela de apagar")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(2).multilineTextAlignment(.center)
                Spacer(minLength: 0)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    b("30 min", 30); b("1 h", 60); b("2 h", 120); b(L("Sem fim"), nil)
                }
            }
        }
        .padding(14)
    }
    private func b(_ t: String, _ m: Int?) -> some View {
        Button { Haptics.tap(); withAnimation(Anim.tab) { a.start(minutes: m) } } label: {
            Text(t).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.9)).frame(maxWidth: .infinity).frame(height: 30)
                .background(Capsule().fill(.white.opacity(0.1))).contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}
