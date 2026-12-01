import SwiftUI
import AppKit

/// Texto em carrossel: se não couber, rola em loop (pausa no começo). Animado pelo Core Animation
/// (GPU) — não redesenha o SwiftUI a cada quadro. Se couber, fica parado.
struct Marquee: NSViewRepresentable {
    let text: String
    var size: CGFloat = 11
    var weight: NSFont.Weight = .semibold
    var color: NSColor = .white

    func makeNSView(context: Context) -> MarqueeView { MarqueeView() }
    func updateNSView(_ v: MarqueeView, context: Context) {
        v.configure(text: text, font: .systemFont(ofSize: size, weight: weight), color: color)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MarqueeView, context: Context) -> CGSize? {
        let h = ceil(NSFont.systemFont(ofSize: size, weight: weight).boundingRectForFont.height)
        let natural = nsView.textWidth
        return CGSize(width: min(proposal.width ?? natural, natural), height: h)
    }
}

final class MarqueeView: NSView {
    private let holder = CALayer()
    private let a = CATextLayer(), b = CATextLayer()
    private let fade = CAGradientLayer()
    private(set) var textWidth: CGFloat = 0
    private var key = ""
    private let gap: CGFloat = 36

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        for t in [a, b] { t.alignmentMode = .left; t.truncationMode = .none; holder.addSublayer(t) }
        layer?.addSublayer(holder)
        fade.startPoint = CGPoint(x: 0, y: 0.5); fade.endPoint = CGPoint(x: 1, y: 0.5)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(text: String, font: NSFont, color: NSColor) {
        let k = "\(text)|\(font.pointSize)|\(color)"
        guard k != key else { return }
        key = k
        let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        textWidth = ceil(attr.size().width)
        a.string = attr; b.string = attr
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 2
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let h = bounds.height
        for t in [a, b] { t.contentsScale = scale }
        a.frame = CGRect(x: 0, y: 0, width: textWidth + 2, height: h)
        b.frame = CGRect(x: textWidth + gap, y: 0, width: textWidth + 2, height: h)
        holder.frame = CGRect(x: 0, y: 0, width: textWidth * 2 + gap, height: h)
        holder.removeAllAnimations()
        let overflow = textWidth > bounds.width + 1
        b.isHidden = !overflow
        if overflow {
            // bordas esmaecidas e rolagem contínua (~30 pt/s) com pausa de 1,5 s no início de cada volta
            fade.frame = bounds
            fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
            fade.locations = [0, 0.06, 0.9, 1]
            layer?.mask = fade
            let dist = textWidth + gap
            let travel = Double(dist / 30), pause = 1.5
            let anim = CAKeyframeAnimation(keyPath: "position.x")
            let x0 = holder.position.x
            anim.values = [x0, x0, x0 - dist]
            anim.keyTimes = [0, NSNumber(value: pause / (pause + travel)), 1]
            anim.duration = pause + travel
            anim.repeatCount = .infinity
            holder.add(anim, forKey: "marquee")
        } else {
            layer?.mask = nil
        }
        CATransaction.commit()
    }
}
