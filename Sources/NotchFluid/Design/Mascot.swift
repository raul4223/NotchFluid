// O desenho do mascote é reservado ao autor e fica fora da licença Apache 2.0 do projeto (ver "Licença" no README).
import SwiftUI

/// A gota do NotchFluid: vidro que escorre do notch, com dois olhos e um sorriso (a mesma do ícone do app).
struct DropShape: Shape {
    /// 0 = recolhida no notch … 1 = gota inteira
    var fall: CGFloat = 1
    var closed = true
    var animatableData: CGFloat { get { fall } set { fall = newValue } }
    func path(in r: CGRect) -> Path {
        let w = r.width, side = r.minY + r.height * 0.12, bottom = r.minY + r.height * (0.12 + 0.88 * fall)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: side))
        p.addCurve(to: CGPoint(x: r.midX, y: bottom), control1: CGPoint(x: r.minX + w * 0.24, y: side), control2: CGPoint(x: r.minX + w * 0.24, y: bottom))
        p.addCurve(to: CGPoint(x: r.maxX, y: side), control1: CGPoint(x: r.minX + w * 0.76, y: bottom), control2: CGPoint(x: r.minX + w * 0.76, y: side))
        if closed { p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.minY)); p.closeSubpath() }
        return p
    }
}

struct Mascot: View {
    var fall: CGFloat = 1
    var color = Color(red: 0.22, green: 0.86, blue: 1)
    @LState private var blink = false
    private let timer = Timer.publish(every: 3.4, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, face = h * 0.9
            ZStack {
                DropShape(fall: fall).fill(LinearGradient(stops: [.init(color: color.opacity(0), location: 0), .init(color: color.opacity(0.22), location: 0.4), .init(color: color.opacity(0.95), location: 1)], startPoint: .top, endPoint: .bottom))
                DropShape(fall: fall, closed: false).stroke(LinearGradient(colors: [color, color, .white], startPoint: .top, endPoint: .bottom), lineWidth: max(1.5, h * 0.022))
                HStack(spacing: face * 0.36) { eye(face); eye(face) }.position(x: w / 2, y: h * 0.47)
                Smile().stroke(.white, style: StrokeStyle(lineWidth: face * 0.045, lineCap: .round)).frame(width: face * 0.27, height: face * 0.08).position(x: w / 2, y: h * 0.68)
            }
            .shadow(color: color.opacity(0.55), radius: h * 0.12, y: h * 0.03)
            // as pontas somem no painel: parece líquido descendo do notch
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.3), .init(color: .white, location: 0.7), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing).padding(.vertical, -40))
        }
        .onReceive(timer) { _ in
            withAnimation(.easeOut(duration: 0.07)) { blink = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { withAnimation(.easeOut(duration: 0.09)) { blink = false } }
        }
        .accessibilityHidden(true)
    }
    private func eye(_ f: CGFloat) -> some View { Circle().fill(.white).frame(width: f * 0.12, height: f * 0.12).scaleEffect(y: blink ? 0.12 : 1) }
    private struct Smile: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path(); p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX, y: r.maxY * 1.7)); return p
        }
    }
}
