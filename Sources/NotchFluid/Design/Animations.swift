import SwiftUI
/// Animações que leem a "Fluidez do líquido" (Prefs.fluidity, 0…1) ao vivo.
enum Anim {
    static var f: Double { Prefs.shared.fluidity }
    static var open:  Animation { .spring(response: 0.36 + 0.24 * f, dampingFraction: 0.88 - 0.30 * f) }
    static var close: Animation { .spring(response: 0.32 + 0.12 * f, dampingFraction: 0.92 - 0.10 * f) }
    static var peek:  Animation { .spring(response: 0.26 + 0.10 * f, dampingFraction: 0.78 - 0.24 * f) }
    static var content: Animation { .spring(response: 0.40, dampingFraction: 0.86).delay(0.05) }
    static var tab:   Animation { .spring(response: 0.34 + 0.06 * f, dampingFraction: 0.84 - 0.08 * f) }
    // keyframes da gota (usados no Plan do NotchRootView)
    static var blobSpring: Spring { Spring(response: 0.36 + 0.14 * f, dampingRatio: 0.86 - 0.26 * f) }
    static var squash: CGFloat { CGFloat(0.02 + 0.08 * f) }   // amplitude do squash & stretch
}
