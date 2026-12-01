import SwiftUI

/// "hello" cursivo de traço único (monoline), no espírito da tela de boas-vindas do Mac.
/// É um caminho contínuo: animar `.trim(from: 0, to: progresso)` faz a palavra "se escrever".
struct HelloShape: Shape {
    static let designSize = CGSize(width: 470, height: 200)

    func path(in rect: CGRect) -> Path {
        var p = Path()
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

        // h — subida, laço alto, haste, corcova
        p.move(to: pt(12, 168))
        p.addCurve(to: pt(98, 48), control1: pt(46, 150), control2: pt(88, 96))
        p.addCurve(to: pt(80, 26), control1: pt(106, 22), control2: pt(90, 14))
        p.addCurve(to: pt(64, 170), control1: pt(68, 44), control2: pt(66, 120))
        p.addCurve(to: pt(122, 116), control1: pt(76, 136), control2: pt(100, 110))
        p.addCurve(to: pt(132, 162), control1: pt(140, 122), control2: pt(128, 146))
        p.addCurve(to: pt(166, 160), control1: pt(136, 178), control2: pt(154, 174))
        // e
        p.addCurve(to: pt(208, 112), control1: pt(186, 146), control2: pt(214, 128))
        p.addCurve(to: pt(172, 136), control1: pt(200, 94), control2: pt(172, 108))
        p.addCurve(to: pt(232, 160), control1: pt(172, 172), control2: pt(206, 180))
        // l (1)
        p.addCurve(to: pt(290, 48), control1: pt(258, 138), control2: pt(286, 92))
        p.addCurve(to: pt(270, 34), control1: pt(292, 18), control2: pt(274, 16))
        p.addCurve(to: pt(272, 164), control1: pt(262, 76), control2: pt(258, 138))
        p.addCurve(to: pt(306, 160), control1: pt(280, 180), control2: pt(296, 174))
        // l (2)
        p.addCurve(to: pt(352, 48), control1: pt(324, 136), control2: pt(348, 92))
        p.addCurve(to: pt(332, 34), control1: pt(354, 18), control2: pt(336, 16))
        p.addCurve(to: pt(334, 164), control1: pt(324, 76), control2: pt(320, 138))
        p.addCurve(to: pt(372, 156), control1: pt(342, 180), control2: pt(362, 174))
        // o + cauda
        p.addCurve(to: pt(410, 112), control1: pt(378, 136), control2: pt(390, 112))
        p.addCurve(to: pt(420, 166), control1: pt(436, 112), control2: pt(440, 152))
        p.addCurve(to: pt(388, 138), control1: pt(404, 180), control2: pt(380, 170))
        p.addCurve(to: pt(458, 116), control1: pt(394, 114), control2: pt(428, 112))

        // escala do espaço de desenho para o rect, mantendo proporção e centralizando
        let d = Self.designSize
        let s = min(rect.width / d.width, rect.height / d.height)
        let tx = rect.midX - d.width * s / 2, ty = rect.midY - d.height * s / 2
        return p.applying(CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: tx, ty: ty))
    }
}
