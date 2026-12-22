import AppKit
import SwiftUI

/// Cores da bolha. `tint` é o tom do vidro logo abaixo do notch, `deep` o tom na base,
/// `rim` a borda acesa e `glow` a luz refratada que se acumula embaixo.
struct NotchPalette: Identifiable, Equatable {
    let id: String
    let name: String
    let tint: NSColor
    let deep: NSColor
    let rim: NSColor
    let glow: NSColor

    private static func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    static let presets: [NotchPalette] = [
        .init(id: "oceano",   name: L("Oceano"),   tint: c(0.015, 0.025, 0.07), deep: c(0.04, 0.09, 0.26), rim: c(0.55, 0.86, 1),    glow: c(0.32, 0.58, 1)),
        .init(id: "grafite",  name: L("Grafite"),  tint: c(0.03, 0.03, 0.035),  deep: c(0.13, 0.13, 0.15), rim: c(0.92, 0.93, 0.96), glow: c(0.72, 0.76, 0.84)),
        .init(id: "aurora",   name: "Aurora",   tint: c(0.01, 0.05, 0.05),   deep: c(0.02, 0.20, 0.18), rim: c(0.48, 1, 0.84),    glow: c(0.2, 0.88, 0.7)),
        .init(id: "ametista", name: L("Ametista"), tint: c(0.04, 0.015, 0.07),  deep: c(0.20, 0.06, 0.32), rim: c(0.86, 0.64, 1),    glow: c(0.66, 0.4, 1)),
        .init(id: "rosa",     name: L("Rosa"),     tint: c(0.07, 0.015, 0.04),  deep: c(0.30, 0.05, 0.18), rim: c(1, 0.62, 0.82),    glow: c(1, 0.4, 0.66)),
        .init(id: "brasa",    name: L("Brasa"),    tint: c(0.07, 0.025, 0.01),  deep: c(0.30, 0.10, 0.03), rim: c(1, 0.76, 0.46),    glow: c(1, 0.5, 0.2)),
    ]

    /// Paleta gerada a partir de uma cor escolhida pela pessoa.
    static func custom(_ color: NSColor) -> NotchPalette {
        let b = color.usingColorSpace(.sRGB) ?? .systemBlue
        let r = b.redComponent, g = b.greenComponent, bl = b.blueComponent
        func mixWhite(_ k: CGFloat) -> NSColor { c(r + (1 - r) * k, g + (1 - g) * k, bl + (1 - bl) * k) }
        return .init(id: "custom", name: L("Personalizada"),
                     tint: c(r * 0.08, g * 0.08, bl * 0.08), deep: c(r * 0.32, g * 0.32, bl * 0.32),
                     rim: mixWhite(0.45), glow: b)
    }

    static var current: NotchPalette { Prefs.shared.palette }
}

extension NSColor {
    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? .black
        return String(format: "%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
    convenience init?(hex: String) {
        guard hex.count == 6, let v = Int(hex, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}
