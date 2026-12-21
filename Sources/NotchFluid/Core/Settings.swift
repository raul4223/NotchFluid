import Foundation
enum Settings {
    private static let d = UserDefaults.standard
    static var didOnboard: Bool { get { d.bool(forKey: "didOnboard") } set { d.set(newValue, forKey: "didOnboard") } }
    /// Versão do onboarding já concluída. Subir `currentOnboarding` faz todo mundo ver as boas-vindas de novo uma vez.
    static let currentOnboarding = 3
    static var onboardingDone: Bool {
        get { d.integer(forKey: "onboardingVersion") >= currentOnboarding }
        set { d.set(newValue ? currentOnboarding : 0, forKey: "onboardingVersion"); didOnboard = newValue }
    }
    static var openOnHover: Bool { get { d.object(forKey: "openOnHover") as? Bool ?? true } set { d.set(newValue, forKey: "openOnHover") } }
    static var hoverDelay: Double { get { d.object(forKey: "hoverDelay") as? Double ?? 0.18 } set { d.set(newValue, forKey: "hoverDelay") } }
    static var haptics: Bool { get { d.object(forKey: "haptics") as? Bool ?? true } set { d.set(newValue, forKey: "haptics") } }
    static var liveActivities: Bool { get { d.object(forKey: "liveActivities") as? Bool ?? false } set { d.set(newValue, forKey: "liveActivities") } }
}
