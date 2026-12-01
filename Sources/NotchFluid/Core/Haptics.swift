import AppKit
enum Haptics {
    static func tap() {
        guard Settings.haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}
