import Foundation
import IOKit.pwr_mgt

/// Mantém o Mac (e a tela) acordado pelo tempo escolhido. Só age quando a pessoa liga.
final class AwakeModel: ObservableObject {
    static let shared = AwakeModel()
    @Published private(set) var isOn = false
    @Published private(set) var until: Date?            // nil com isOn = sem hora para acabar
    @Published private(set) var startedAt = Date()
    private var assertion = IOPMAssertionID(0)
    private var timer: Timer?

    func start(minutes: Int?) {
        stop()
        guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                          IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                          "NotchFluid: ficar acordado" as CFString, &assertion) == kIOReturnSuccess else { return }
        startedAt = Date()
        until = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        isOn = true
        if let u = until {
            let t = Timer(fire: u, interval: 0, repeats: false) { [weak self] _ in self?.stop() }
            RunLoop.main.add(t, forMode: .common); timer = t
        }
    }
    func stop() {
        timer?.invalidate(); timer = nil
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
        if isOn { isOn = false; until = nil }
    }
    /// "41:51" restante, ou o tempo ligado quando não há limite.
    func label(at now: Date = Date()) -> String {
        TimerModel.format(max(0, Int((until.map { $0.timeIntervalSince(now) } ?? now.timeIntervalSince(startedAt)).rounded())))
    }
}
