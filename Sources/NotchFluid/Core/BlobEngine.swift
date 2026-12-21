import AppKit
import SwiftUI

/// Mola amortecida (integração semi-implícita). `response` = período (s); `damping` = razão de amortecimento.
struct SpringValue {
    var x: CGFloat
    var v: CGFloat = 0
    var target: CGFloat
    init(_ x: CGFloat) { self.x = x; self.target = x }
    mutating func step(_ dt: CGFloat, response: CGFloat, damping: CGFloat) {
        let k = pow(2 * .pi / max(response, 0.05), 2)
        let c = 2 * damping * sqrt(k)
        v += (-k * (x - target) - c * v) * dt
        x += v * dt
    }
    func atRest(_ eps: CGFloat, _ veps: CGFloat) -> Bool { abs(v) < veps && abs(x - target) < eps }
    mutating func snap() { x = target; v = 0 }
}

/// A bolha do notch desenhada em Core Animation (GPU), dirigida por uma física própria.
///
/// Por quê: no NSPanel transparente o SwiftUI rasteriza na CPU; animar a forma pelo SwiftUI perdia quadros e
/// o conteúdo e o fundo andavam separados (o conteúdo aparecia antes da bolha). Aqui UMA física move o fundo,
/// a máscara do conteúdo e a opacidade do conteúdo no mesmo quadro — o conteúdo nunca aparece fora da bolha.
///
/// Fluido: a altura lidera a largura (a gota "pinga" e depois espalha) e a velocidade estica a forma.
/// Aberta, a superfície inteira (laterais e base) ondula devagar, como líquido com tensão superficial:
/// cada ponto do contorno é deslocado pela normal por uma soma de ondas que correm ao longo da borda.
/// O topo fica preso à borda da tela (sem onda), então fechado continua idêntico ao notch.
final class BlobView: NSView {
    // MARK: camadas (todas dentro de `root`, que tem y para baixo)
    private let root = CALayer()
    private let haloOuter = CALayer()              // máscara: só FORA da forma (o corpo é translúcido)
    private let haloOutsideMask = CAShapeLayer()
    private let haloHolder = CALayer()
    private let haloFade = CAGradientLayer()
    private let halo = CAShapeLayer()
    private let body = CALayer()
    private let bodyMask = CAShapeLayer()
    private let bodyGradient = CAGradientLayer()
    private let lens = CAGradientLayer()
    private let lensCore = CAGradientLayer()
    private let rimHolder = CALayer()
    private let rimFade = CAGradientLayer()
    private let rimGlow = CAShapeLayer()
    private let rimLine = CAShapeLayer()

    private weak var glassView: NSView?
    /// O vidro nativo acompanha a bolha (posição e raio), para a refração da Apple cair na borda dela.
    weak var glassEffect: NSGlassEffectView?
    private static let setPathSel = NSSelectorFromString("_setPath:")
    /// API interna do macOS 26 que dá ao vidro um formato livre; sem ela, cai no retângulo arredondado.
    static let glassTakesPath = NSGlassEffectView.instancesRespond(to: setPathSel)
    private let glassMask = CAShapeLayer()
    private weak var contentView_: NSView?
    private let contentMask = CAShapeLayer()

    // MARK: física
    private var w = SpringValue(185), h = SpringValue(32), tr = SpringValue(0), br = SpringValue(10)
    private var swell = SpringValue(0)       // pt que a base incha na direção do cursor (sem quique)
    private var swellX: CGFloat = 0.5
    private var swellXTarget: CGFloat = 0.5
    private var energy: CGFloat = 0          // agitação extra das ondas (pulsos), decai sozinha
    private var phase: CGFloat = 0           // tempo das ondas
    private var openRefH: CGFloat = 266
    private var closing = false
    var notchHeight: CGFloat = 32

    /// Conteúdo "aberto" está sendo exibido? (controla o fade do conteúdo e quando avisar o colapso)
    var isShowingOpenContent: () -> Bool = { false }
    /// Chamado uma vez quando a bolha encolheu o bastante ao fechar (o SwiftUI troca para o conteúdo fechado).
    var onCollapsed: (() -> Void)?
    private var collapseFired = true

    private static let debug = ProcessInfo.processInfo.environment["NF_LOG"] != nil
    private var dbgFrames = 0
    private var link: CADisplayLink?
    private var fastRate = true
    private var palette = Prefs.shared.palette
    private var glassFrame = 0
    private var lastTimestamp: CFTimeInterval = 0
    private var transparency: CGFloat = CGFloat(Prefs.shared.transparency)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        buildLayers()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // só desenha; cliques vão para o conteúdo

    func attach(glass: NSView, content: NSView) {
        glassView = glass
        glass.wantsLayer = true
        glass.layer?.mask = glassMask
        contentView_ = content
        content.wantsLayer = true
        content.layer?.mask = contentMask
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, link == nil else { return }
        let l = displayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        render()
        wake()
    }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        root.frame = bounds
        for l in [haloOuter, haloOutsideMask, haloHolder, halo, body, bodyMask, rimHolder, rimGlow, rimLine]
            as [CALayer] { l.frame = bounds }
        glassMask.frame = glassView?.bounds ?? bounds
        contentMask.frame = contentView_?.bounds ?? bounds
        CATransaction.commit()
        render()
    }

    // MARK: API

    func jump(to t: ShapeTarget) {
        w = SpringValue(t.w); h = SpringValue(t.h); tr = SpringValue(t.topR); br = SpringValue(t.bottomR)
        render()
    }

    func setTarget(_ t: ShapeTarget, kind: ShapeKind) {
        w.target = t.w; h.target = t.h; tr.target = t.topR; br.target = t.bottomR
        switch kind {
        case .open:
            closing = false
            openRefH = max(t.h, notchHeight + 40)
            collapseFired = false
            // a gota já sai com um pouco de impulso para baixo (pinga antes de espalhar)
            h.v += 260 + 340 * f
            energy = max(energy, 0.5)          // a superfície chega agitada e acalma
        case .close:
            closing = true
            collapseFired = false
            swell.target = 0
        case .morph:
            if t.h > notchHeight + 40 { openRefH = t.h; closing = false }
        case .peek:
            // Aviso (volume, download…): a bolha pequena também vira vidro, então a referência é a altura dela.
            if t.h > notchHeight + 24 {
                if closing, !collapseFired { collapseFired = true; onCollapsed?() }
                openRefH = t.h; closing = false
            }
        }
        wake()
    }

    /// Cursor sobre a bolha: a base incha suavemente na direção dele (sem quicar).
    func hover(fraction fx: CGFloat, strength: CGFloat) {
        swellXTarget = min(max(fx, 0), 1)
        swell.target = strength * (1.5 + 2.5 * f)
        wake()
    }

    func endHover() { swell.target = 0; wake() }

    /// Pulso (timer terminou etc.): uma onda de agitação percorre a superfície.
    func pulse() { energy = min(energy + 1.6, 2.5); wake() }

    /// Redesenha com as preferências atuais (estilo, altura e suavidade do vidro).
    func refresh() { render() }

    func setTransparency(_ t: Double) { transparency = CGFloat(t); render() }

    // MARK: loop

    private var f: CGFloat { CGFloat(Prefs.shared.fluidity) }

    private func wake() {
        lastTimestamp = 0
        setFastRate(true)
        link?.isPaused = false
    }

    private func setFastRate(_ fast: Bool) {
        guard fast != fastRate, let link else { return }
        fastRate = fast
        // parado e aberto, só as ondas lentas se mexem: 30 qps bastam e poupam GPU/bateria
        link.preferredFrameRateRange = fast ? .default : CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
    }

    @objc private func tick(_ l: CADisplayLink) {
        let now = l.timestamp
        var dt = lastTimestamp == 0 ? 1.0 / 120 : CGFloat(now - lastTimestamp)
        lastTimestamp = now
        dt = min(max(dt, 1.0 / 240), 1.0 / 20)

        // parâmetros a partir da fluidez (0 = firme … 1 = mais líquido)
        var zeta = 0.96 - 0.58 * f
        var rh = 0.30 + 0.14 * f, rw = 0.40 + 0.16 * f, rr = 0.38 + 0.12 * f
        if closing { zeta = min(1, zeta + 0.18); rh *= 0.85; rw *= 0.85; rr *= 0.85 }

        // sub-passos para estabilidade com molas rígidas
        let steps = 2
        let sdt = dt / CGFloat(steps)
        for _ in 0..<steps {
            h.step(sdt, response: rh, damping: zeta)
            w.step(sdt, response: rw, damping: min(1, zeta + 0.12))   // de lado balança menos que na vertical
            tr.step(sdt, response: rr, damping: min(1, zeta + 0.1))
            br.step(sdt, response: rr, damping: zeta)
            swell.step(sdt, response: 0.45, damping: 1)        // criticamente amortecido: nada de quique
        }
        swellX += (swellXTarget - swellX) * min(1, dt * 6)
        energy *= exp(-dt * 0.9)
        phase += dt
        // nunca menor que o notch (evita "furo" no notch físico ao quicar)
        if h.x < notchHeight * 0.9 { h.x = notchHeight * 0.9; h.v = max(h.v, 0) }
        if w.x < 40 { w.x = 40; w.v = max(w.v, 0) }

        render()

        if !collapseFired, closing, openness < 0.28 {
            collapseFired = true
            onCollapsed?()
        }

        let settled = h.atRest(0.08, 1.5) && w.atRest(0.08, 1.5) && tr.atRest(0.08, 1.5) && br.atRest(0.08, 1.5)
            && swell.atRest(0.05, 0.6) && abs(swellX - swellXTarget) < 0.002 && energy < 0.02
        if BlobView.debug {
            dbgFrames += 1
            if dbgFrames % 120 == 0 {
                NSLog("blob h=%.2f/%.2f v=%.2f w=%.2f/%.2f tr=%.2f br=%.2f sw=%.2f e=%.3f open=%.2f",
                      h.x, h.target, h.v, w.x, w.target, tr.x, br.x, swell.x, energy, openness)
            }
        }
        if settled {
            if openness > 0.01 {
                setFastRate(false)               // aberto: segue ondulando, em ritmo baixo
            } else {
                h.snap(); w.snap(); tr.snap(); br.snap(); swell.snap(); swellX = swellXTarget; energy = 0
                render()
                if closing, !collapseFired { collapseFired = true; onCollapsed?() }
                l.isPaused = true
            }
        } else {
            setFastRate(true)
        }
    }

    private var openness: CGFloat {
        min(max((h.x - notchHeight) / max(openRefH - notchHeight, 1), 0), 1)
    }

    // MARK: desenho

    /// Contorno com a superfície do fluido: ondas que correm pela borda + inchaço perto do cursor.
    private func fluidPath(_ rect: CGRect, p: CGFloat) -> CGPath {
        let shape = NotchShape(topRadius: max(tr.x, 0), bottomRadius: max(br.x, 0))
        let spacing: CGFloat = 3
        let base = shape.outline(in: rect, spacing: spacing)
        let n = base.count
        let path = CGMutablePath()
        guard n > 3 else { return path }

        let amp = p * (0.35 + 0.55 * f) * (1 + 0.6 * energy)
        let sw = swell.x * p
        let cx = rect.minX + rect.width * swellX
        let sigma = max(rect.width * 0.18, 30)
        let fix0 = notchHeight * 0.6, fix1 = notchHeight + 30   // topo preso: sem onda perto da tela
        let low0 = rect.height * 0.35
        let t = phase
        if amp < 0.01 && abs(sw) < 0.01 {
            path.addLines(between: base); path.closeSubpath(); return path
        }

        var out = [CGPoint](repeating: .zero, count: n)
        for i in 0..<n {
            let a = base[(i + n - 1) % n], b = base[(i + 1) % n], c = base[i]
            // normal para fora (sentido horário com y para baixo → gira a tangente -90°)
            var nx = b.y - a.y, ny = -(b.x - a.x)
            let len = max(hypot(nx, ny), 1e-6); nx /= len; ny /= len
            let s = CGFloat(i) * spacing
            // ondas longas e lentas: a superfície "respira", sem tremer
            let wave = 0.7 * sin(s / 52 - t * 0.8)
                     + 0.3 * sin(s / 31 + t * 0.55 + 1.7)
            let fix = smooth(fix0, fix1, c.y)
            let low = smooth(low0, rect.maxY, c.y)
            let dx = (c.x - cx) / sigma
            let d = amp * wave * fix + sw * exp(-dx * dx) * low
            out[i] = CGPoint(x: c.x + nx * d, y: c.y + ny * d)
        }
        path.addLines(between: out)
        path.closeSubpath()
        return path
    }

    private func render() {
        let W = bounds.width, H = bounds.height
        guard W > 0, H > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        // stretch conservando volume: a velocidade vertical estica a gota ao pingar
        let sq = min(max(h.v * (0.00018 + 0.00055 * f), -0.10), 0.14)
        let sy = 1 + sq, sx = 1 - sq * 0.55
        // Limite macio: no quique (fluidez alta) a bolha não pode passar da janela, senão a borda é cortada.
        // Até o tamanho-alvo nada muda; acima dele o excesso é comprimido suavemente até o limite.
        let maxW = W - 2 * 22, maxH = H - 22
        let ew = soften(max(w.x * sx, 1), knee: min(max(w.target, 1), maxW - 24), limit: maxW)
        let eh = soften(max(h.x * sy, 1), knee: min(max(h.target, 1), maxH - 24), limit: maxH)
        let rect = CGRect(x: (W - ew) / 2, y: 0, width: ew, height: eh)
        let p = openness
        let down = fluidPath(rect, p: p)
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: H)
        let up = down.copy(using: &flip) ?? down

        // transparência 0 = cor sólida … 1 = vidro limpo (só a faixa preta do notch)
        let k = pow(1 - min(max(transparency, 0), 1), 1.15)

        bodyMask.path = down
        let paint = rect.insetBy(dx: -10, dy: 0).offsetBy(dx: 0, dy: 0)
        bodyGradient.frame = CGRect(x: paint.minX, y: 0, width: paint.width, height: eh + 10)
        let gh = eh + 10
        let notchStop = min(0.9, (notchHeight + 6) / gh)
        let ink = palette.tint.usingColorSpace(.sRGB) ?? .black
        let navy = palette.deep.usingColorSpace(.sRGB) ?? .black
        func mix(_ c: NSColor, _ a: CGFloat) -> CGColor {   // preto (fechado) → cor com alpha (aberto)
            let alpha = 1 + (a - 1) * p
            return NSColor(red: c.redComponent * p, green: c.greenComponent * p, blue: c.blueComponent * p, alpha: alpha).cgColor
        }
        if Prefs.shared.glassStyle == .dynamic {
            // Vidro dinâmico: preto puro saindo do notch que se dissolve em vidro limpo até a base.
            // Muitas paradas numa curva suave (smootherstep), senão aparece a faixa onde o degradê começa.
            let depth = CGFloat(Prefs.shared.glassDepth), soft = CGFloat(Prefs.shared.glassSoftness)
            let room = 1 - notchStop
            let end = min(1, notchStop + room * (0.45 + 0.55 * depth))
            let start = max(notchStop * 0.8, end - room * (0.12 + 0.88 * soft))
            let base = min(1, 0.70 * (1 - min(max(transparency, 0), 1)))      // cor que ainda sobra na base
            var colors: [CGColor] = [NSColor.black.cgColor], locs: [NSNumber] = [0]
            let n = 14
            for i in 0...n {
                let t = CGFloat(i) / CGFloat(n)
                let e = t * t * t * (t * (t * 6 - 15) + 10)
                let r = ink.redComponent + (navy.redComponent - ink.redComponent) * e
                let g = ink.greenComponent + (navy.greenComponent - ink.greenComponent) * e
                let bl = ink.blueComponent + (navy.blueComponent - ink.blueComponent) * e
                let tintIn = min(1, e * 1.6) * p
                colors.append(NSColor(red: r * tintIn, green: g * tintIn, blue: bl * tintIn,
                                      alpha: 1 - (1 - base) * e * p).cgColor)
                locs.append(NSNumber(value: Double(start + (end - start) * t)))
            }
            bodyGradient.colors = colors
            bodyGradient.locations = locs
        } else {
            // Preto só na faixa do notch (some na tela); abaixo, o vidro fica quase limpo.
            bodyGradient.colors = [NSColor.black.cgColor, NSColor.black.cgColor,
                                   mix(ink, min(1, 0.06 + 0.94 * k)),
                                   mix(navy, k), mix(navy, k)]
            bodyGradient.locations = [0, NSNumber(value: Double(notchStop)),
                                      NSNumber(value: Double(min(0.95, notchStop + 0.16))), 0.6, 1]
        }

        lens.frame = CGRect(x: rect.midX - ew * 0.375, y: eh + 6 - 90, width: ew * 0.75, height: 180)
        lensCore.frame = CGRect(x: rect.midX - ew * 0.14, y: eh - 2 - 26, width: ew * 0.28, height: 52)
        let lensK: CGFloat = Prefs.shared.glassStyle == .dynamic ? 0.45 : 1
        lens.opacity = Float(p * lensK)
        lensCore.opacity = Float(p * lensK)


        for l in [rimGlow, rimLine] { l.path = down }
        rimFade.frame = CGRect(x: paint.minX, y: 0, width: paint.width, height: eh + 10)
        let start = min(0.5, 8 / gh)
        rimFade.locations = [0, NSNumber(value: Double(start)), NSNumber(value: Double(min(0.9, start + 0.22))), 1]
        rimHolder.opacity = Float(p * p)

        halo.path = down
        let outside = CGMutablePath()
        outside.addRect(bounds.insetBy(dx: -40, dy: -40))
        outside.addPath(down)
        haloOutsideMask.path = outside
        haloFade.frame = CGRect(x: rect.minX - 30, y: 0, width: ew + 60, height: eh + 30)
        haloOuter.opacity = Float(p)

        glassMask.path = up
        glassView?.layer?.opacity = Float(p)
        if let g = glassEffect, Self.glassTakesPath {
            // Liquid Glass no formato exato da bolha: a lente (refração) acompanha a borda que ondula.
            if g.frame != bounds { g.frame = bounds }
            // Trocar o formato do vidro custa ao WindowServer. Em movimento: todo quadro; parado
            // (só respirando, ondas < 1 pt): a cada 3 quadros — a máscara exata continua por quadro.
            glassFrame &+= 1
            if fastRate || glassFrame % 3 == 0 { _ = g.perform(Self.setPathSel, with: up) }
        } else if let g = glassEffect {
            // retângulo arredondado que cabe por fora da superelipse (raio menor = canto mais "cheio"),
            // então a máscara recorta o excesso e a lente da borda coincide com a borda da bolha
            let out: CGFloat = 1.5
            let gr = CGRect(x: rect.minX - out, y: H - eh - out, width: ew + 2 * out, height: eh + out + 4)
            if g.frame != gr { g.frame = gr }
            let r = min(max(br.x, 0) * 0.72, gr.height / 2, gr.width / 2)
            if abs(g.cornerRadius - r) > 0.5 { g.cornerRadius = r }
        }

        contentMask.path = up
        if let c = contentView_?.layer {
            c.opacity = isShowingOpenContent() ? Float(smooth(0.35, 0.85, p)) : 1
            // o conteúdo acompanha metade do estiramento, ancorado no topo
            let csx = 1 - sq * 0.25, csy = 1 + sq * 0.45
            var tf = CATransform3DIdentity
            tf = CATransform3DTranslate(tf, W / 2, H, 0)
            tf = CATransform3DScale(tf, csx, csy, 1)
            tf = CATransform3DTranslate(tf, -W / 2, -H, 0)
            c.sublayerTransform = tf
        }
    }

    private func soften(_ x: CGFloat, knee: CGFloat, limit: CGFloat) -> CGFloat {
        guard x > knee else { return x }
        let room = max(limit - knee, 1)
        return knee + room * tanh((x - knee) / room)
    }

    private func smooth(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private func stroke(_ l: CAShapeLayer, _ c: NSColor, _ width: CGFloat) {
        l.fillColor = nil
        l.strokeColor = c.cgColor
        l.lineWidth = width
        l.lineJoin = .round
        l.lineCap = .round
    }

    private func buildLayers() {
        root.isGeometryFlipped = true
        root.masksToBounds = false
        layer?.addSublayer(root)


        // halo externo com brilho, recortado para aparecer SÓ do lado de fora —
        // por dentro o corpo é translúcido e o halo aparecia como uma 2ª linha deslocada.
        halo.fillColor = nil; halo.lineWidth = 1.5; halo.lineJoin = .round
        halo.shadowRadius = 9
        halo.shadowOpacity = 0.5
        halo.shadowOffset = .zero
        haloHolder.addSublayer(halo)
        haloFade.colors = [NSColor.clear.cgColor, NSColor.white.withAlphaComponent(0.5).cgColor, NSColor.white.cgColor]
        haloFade.locations = [0, 0.3, 1]
        haloHolder.mask = haloFade
        haloOutsideMask.fillRule = .evenOdd
        haloOutsideMask.fillColor = NSColor.white.cgColor
        haloOuter.mask = haloOutsideMask
        haloOuter.addSublayer(haloHolder)
        root.addSublayer(haloOuter)

        // corpo recortado pela forma
        body.mask = bodyMask
        root.addSublayer(body)
        bodyGradient.startPoint = CGPoint(x: 0.5, y: 0)
        bodyGradient.endPoint = CGPoint(x: 0.5, y: 1)
        body.addSublayer(bodyGradient)

        // lente: luz refratada na base (gradiente radial = "elipse desfocada" sem blur; cores em applyPalette)
        body.addSublayer(lens)
        body.addSublayer(lensCore)

        // borda acesa por dentro (só metade de cada traço fica dentro da máscara do corpo):
        // brilho largo e fraco + linha fina e viva = espessura do vidro/menisco do líquido
        rimGlow.fillColor = nil; rimGlow.lineWidth = 7; rimGlow.lineJoin = .round
        rimGlow.shadowRadius = 7
        rimGlow.shadowOpacity = 0.45
        rimGlow.shadowOffset = .zero
        rimLine.fillColor = nil; rimLine.lineWidth = 1.2; rimLine.lineJoin = .round
        rimFade.colors = [NSColor.clear.cgColor, NSColor.clear.cgColor,
                          NSColor.white.withAlphaComponent(0.6).cgColor, NSColor.white.cgColor]
        for l in [rimGlow, rimLine] { rimHolder.addSublayer(l) }
        rimHolder.mask = rimFade
        body.addSublayer(rimHolder)
        applyPalette()
    }

    /// Aplica as cores da paleta escolhida (Ajustes → Aparência → Cor).
    func setPalette(_ p: NotchPalette) { palette = p; applyPalette(); render() }

    private func applyPalette() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let rim = palette.rim, glow = palette.glow
        halo.strokeColor = rim.withAlphaComponent(0.3).cgColor
        halo.shadowColor = rim.cgColor
        rimGlow.strokeColor = rim.withAlphaComponent(0.18).cgColor
        rimGlow.shadowColor = glow.blended(withFraction: 0.4, of: .white)?.cgColor ?? glow.cgColor
        rimLine.strokeColor = (rim.blended(withFraction: 0.45, of: .white) ?? rim).withAlphaComponent(0.7).cgColor
        func radial(_ l: CAGradientLayer, _ c: NSColor, _ a: CGFloat) {
            l.type = .radial
            l.colors = [c.withAlphaComponent(a).cgColor, c.withAlphaComponent(0).cgColor]
            l.startPoint = CGPoint(x: 0.5, y: 0.5)
            l.endPoint = CGPoint(x: 1, y: 1)
        }
        radial(lens, glow, 0.22)
        radial(lensCore, glow.blended(withFraction: 0.75, of: .white) ?? .white, 0.18)
    }
}

/// Container do painel: vidro nativo atrás, bolha (CA) no meio, conteúdo SwiftUI na frente.
final class NotchContainerView: NSView {
    override var isFlipped: Bool { false }
}
