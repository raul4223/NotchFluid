// Desenha o ícone do app em vetor e gera o .icns.
// Uso: swiftc -parse-as-library Resources/AppIcon/make-icon.swift -o /tmp/mkicon && /tmp/mkicon Resources/AppIcon
import SwiftUI
import AppKit

private let cyan = Color(red: 0.16, green: 0.84, blue: 1)

/// Líquido que desce da borda de cima do ícone e forma a gota no centro.
private struct Drop: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, side = r.height * 0.42
        var p = Path()
        p.move(to: CGPoint(x: -20, y: -20)); p.addLine(to: CGPoint(x: w + 20, y: -20)); p.addLine(to: CGPoint(x: w + 20, y: side))
        p.addCurve(to: CGPoint(x: w / 2, y: r.height), control1: CGPoint(x: w * 0.80, y: side), control2: CGPoint(x: w * 0.80, y: r.height))
        p.addCurve(to: CGPoint(x: -20, y: side), control1: CGPoint(x: w * 0.20, y: r.height), control2: CGPoint(x: w * 0.20, y: side))
        p.closeSubpath()
        return p
    }
}
private struct Smile: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); p.move(to: r.origin)
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX, y: r.maxY * 2 - r.minY)); return p
    }
}

private struct Icon: View {
    var small: Bool      // 16–32 px: rosto maior e traços mais grossos
    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 186, style: .continuous)
        ZStack {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.17, green: 0.21, blue: 0.31), Color(red: 0.05, green: 0.07, blue: 0.14), Color(red: 0.02, green: 0.03, blue: 0.08)], startPoint: .top, endPoint: .bottom)
                // luz da gota no fundo
                Ellipse().fill(cyan.opacity(0.40)).frame(width: 640, height: 260).blur(radius: 95).offset(y: 500)
                // gota
                ZStack {
                    Drop().fill(LinearGradient(stops: [.init(color: Color(red: 0.16, green: 0.24, blue: 0.40), location: 0), .init(color: Color(red: 0.13, green: 0.36, blue: 0.62), location: 0.42),
                                                       .init(color: Color(red: 0.05, green: 0.62, blue: 0.92), location: 0.78), .init(color: Color(red: 0.36, green: 0.95, blue: 1), location: 1)], startPoint: .top, endPoint: .bottom))
                    Drop().stroke(LinearGradient(colors: [cyan, cyan, .white], startPoint: .top, endPoint: .bottom), lineWidth: small ? 18 : 9)
                }
                .frame(width: 824, height: 610).shadow(color: cyan.opacity(0.8), radius: 36, y: 12)
                // notch
                UnevenRoundedRectangle(bottomLeadingRadius: 52, bottomTrailingRadius: 52, style: .continuous).fill(.black).frame(width: 380, height: 132)
                // rosto
                HStack(spacing: small ? 170 : 200) { eye; eye }.offset(y: small ? 268 : 282)
                Smile().stroke(.white, style: StrokeStyle(lineWidth: small ? 40 : 26, lineCap: .round)).frame(width: small ? 180 : 150, height: small ? 50 : 40).offset(y: small ? 408 : 398)
            }
            .frame(width: 824, height: 824).clipShape(tile)
            .overlay(tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 5))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 10)
        }
        .frame(width: 1024, height: 1024)
    }
    private var eye: some View { Circle().fill(.white).frame(width: small ? 92 : 68, height: small ? 92 : 68).shadow(color: .white.opacity(0.5), radius: 10) }
}

@main struct Make {
    @MainActor static func main() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1]), set = dir.appendingPathComponent("NotchFluid.iconset")
        func png(_ px: Int, _ u: URL) throws {
            let r = ImageRenderer(content: Icon(small: px <= 64)); r.scale = 1
            let full = r.cgImage!
            let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.interpolationQuality = .high; c.draw(full, in: CGRect(x: 0, y: 0, width: px, height: px))
            try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: u)
        }
        for s in [16, 32, 128, 256, 512] {
            try png(s, set.appendingPathComponent("icon_\(s)x\(s).png")); try png(s * 2, set.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
        }
        try png(1024, dir.appendingPathComponent("icon_1024.png"))
    }
}
