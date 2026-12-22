// Fundo da janela do DMG: o líquido do ícone escorre do app até a pasta Aplicativos.
// Uso: swiftc -parse-as-library Resources/dmg/background.swift -o /tmp/mkbg && /tmp/mkbg Resources/dmg/background.tiff
import SwiftUI
import AppKit

private let cyan = Color(red: 0.16, green: 0.84, blue: 1)
private let W: CGFloat = 660, H: CGFloat = 480      // sobra embaixo: o Finder pode mostrar ou não a barra de caminho

/// Líquido preso na borda de cima, com o notch no meio e uma gota caindo sobre cada lado.
private struct Pool: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: -20, y: -20)); p.addLine(to: CGPoint(x: W + 20, y: -20)); p.addLine(to: CGPoint(x: W + 20, y: 26))
        p.addCurve(to: CGPoint(x: W / 2, y: 74), control1: CGPoint(x: 520, y: 26), control2: CGPoint(x: 470, y: 74))
        p.addCurve(to: CGPoint(x: -20, y: 26), control1: CGPoint(x: 190, y: 74), control2: CGPoint(x: 140, y: 26))
        p.closeSubpath(); return p
    }
}
/// Gota deitada: nasce num fio perto do app e engrossa a caminho da pasta.
private struct Stream: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 268, y: 210))
        p.addCurve(to: CGPoint(x: 384, y: 189), control1: CGPoint(x: 312, y: 209), control2: CGPoint(x: 344, y: 189))
        p.addArc(center: CGPoint(x: 384, y: 210), radius: 21, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        p.addCurve(to: CGPoint(x: 268, y: 210), control1: CGPoint(x: 344, y: 231), control2: CGPoint(x: 312, y: 211))
        p.closeSubpath(); return p
    }
}

private struct Background: View {
    private let liquid = LinearGradient(stops: [.init(color: Color(red: 0.13, green: 0.36, blue: 0.62), location: 0), .init(color: Color(red: 0.05, green: 0.62, blue: 0.92), location: 0.55), .init(color: Color(red: 0.36, green: 0.95, blue: 1), location: 1)], startPoint: .top, endPoint: .bottom)
    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.90, green: 0.96, blue: 1), Color(red: 0.72, green: 0.87, blue: 0.98)], startPoint: .top, endPoint: .bottom)
            Ellipse().fill(cyan.opacity(0.35)).frame(width: 520, height: 170).blur(radius: 60).position(x: W / 2, y: 215)
            Pool().fill(liquid).frame(height: 80).shadow(color: cyan.opacity(0.55), radius: 16, y: 6)
            Pool().stroke(LinearGradient(colors: [cyan, .white], startPoint: .top, endPoint: .bottom), lineWidth: 1.6).frame(height: 80)
            UnevenRoundedRectangle(bottomLeadingRadius: 13, bottomTrailingRadius: 13, style: .continuous).fill(.black).frame(width: 150, height: 25).position(x: W / 2, y: 12.5)
            HStack(spacing: 26) { eye; eye }.position(x: W / 2, y: 43)
            Path { p in p.move(to: CGPoint(x: W / 2 - 9, y: 55)); p.addQuadCurve(to: CGPoint(x: W / 2 + 9, y: 55), control: CGPoint(x: W / 2, y: 64)) }.stroke(.white, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

            text("Arraste para Aplicativos", 21, .bold, 0.95).position(x: W / 2, y: 102)
            text("Drag to Applications", 13, .medium, 0.6).position(x: W / 2, y: 125)

            Stream().fill(LinearGradient(colors: [Color(red: 0.05, green: 0.55, blue: 0.9), Color(red: 0.30, green: 0.90, blue: 1)], startPoint: .leading, endPoint: .trailing)).shadow(color: cyan.opacity(0.6), radius: 10, y: 4)
            Stream().stroke(.white.opacity(0.85), lineWidth: 1.4)
            Circle().fill(Color(red: 0.05, green: 0.55, blue: 0.9)).frame(width: 7, height: 7).position(x: 257, y: 210)
            Circle().fill(Color(red: 0.05, green: 0.55, blue: 0.9).opacity(0.7)).frame(width: 4.5, height: 4.5).position(x: 246, y: 210)
            Path { p in p.move(to: CGPoint(x: 381, y: 201)); p.addLine(to: CGPoint(x: 390, y: 210)); p.addLine(to: CGPoint(x: 381, y: 219)) }.stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))

            VStack(spacing: 5) {
                text("Na primeira vez o macOS pede confirmação: tente abrir e vá em", 11.5, .regular, 0.75)
                text("Ajustes do Sistema › Privacidade e Segurança › Abrir Mesmo Assim", 11.5, .semibold, 0.9)
                text("First launch: System Settings › Privacy & Security › Open Anyway", 11, .regular, 0.6)
            }
            .padding(.horizontal, 20).padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.8), lineWidth: 1))
            .position(x: W / 2, y: 350)
        }
        .frame(width: W, height: H).clipped()
    }
    private var eye: some View { Circle().fill(.white).frame(width: 7.5, height: 7.5) }
    private func text(_ t: String, _ s: CGFloat, _ w: Font.Weight, _ o: Double) -> some View {
        Text(t).font(.system(size: s, weight: w)).foregroundStyle(Color(red: 0.03, green: 0.10, blue: 0.22).opacity(o)).fixedSize()
    }
}

@main struct Make {
    @MainActor static func main() throws {
        let out = URL(fileURLWithPath: CommandLine.arguments[1])
        let image = NSImage(size: NSSize(width: W, height: H))
        for s in [1.0, 2.0] {
            let r = ImageRenderer(content: Background()); r.scale = s
            let rep = NSBitmapImageRep(cgImage: r.cgImage!); rep.size = NSSize(width: W, height: H)      // 1x e 2x no mesmo arquivo
            image.addRepresentation(rep)
        }
        try NSBitmapImageRep.representationOfImageReps(in: image.representations, using: .tiff, properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.lzw.rawValue])!.write(to: out)
    }
}
