import Foundation
import AppKit
import IOKit
import IOKit.ps

struct DeviceCharge: Identifiable, Equatable {
    let id: String
    let name: String
    let icon: String
    var product: Int? = nil      // código do produto Apple (DeviceArt)
    let percent: Int             // o menor entre os lados, no caso dos fones
    let detail: String           // "E 87% · D 71% · Estojo 40%"
    var charging = false
    var isMac = false
}

/// Bateria do Mac e dos acessórios Bluetooth conectados (AirPods, Beats, teclado, mouse, trackpad e outros que
/// informam a carga ao macOS). Lê o `system_profiler` a cada 3 min e quando a saída de som muda; o Mac avisa por evento.
final class DeviceBattery: ObservableObject {
    static let shared = DeviceBattery()
    @Published private(set) var devices: [DeviceCharge] = []
    @Published private(set) var mac: DeviceCharge?
    var all: [DeviceCharge] { (mac.map { [$0] } ?? []) + devices }

    private let queue = DispatchQueue(label: "nf.devbattery", qos: .utility)
    private var timer: Timer?
    private var known: Set<String>?                       // conectados na leitura anterior
    private var warnedLow: [String: Int] = [:]            // id → menor patamar já avisado
    private var warnedFull: Set<String> = []
    private var macPrev: (pct: Int, plugged: Bool, charging: Bool)?
    private var psSource: CFRunLoopSource?

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 180, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common); timer = t
        psSource = IOPSNotificationCreateRunLoopSource({ _ in DeviceBattery.shared.readMac() }, nil)?.takeRetainedValue()
        if let s = psSource { CFRunLoopAddSource(CFRunLoopGetMain(), s, .commonModes) }
        NotificationCenter.default.addObserver(forName: .nfOutputChanged, object: nil, queue: .main) { [weak self] _ in
            // os fones levam um instante para informar a carga depois de conectar
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.refresh() }
        }
        readMac(); refresh()
    }

    func refresh() {
        queue.async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            p.arguments = ["SPBluetoothDataType", "-json"]
            let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let list = Self.parse(data)
            DispatchQueue.main.async { self.apply(list) }
        }
    }

    static func parse(_ data: Data) -> [DeviceCharge] {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = o["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var out: [DeviceCharge] = []
        for r in roots {
            for entry in (r["device_connected"] as? [[String: Any]]) ?? [] {
                for (name, v) in entry {
                    guard let v = v as? [String: Any] else { continue }
                    func pct(_ k: String) -> Int? {
                        (v["device_batteryLevel" + k] as? String).flatMap { Int($0.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) }
                    }
                    let l = pct("Left"), rr = pct("Right"), c = pct("Case"), m = pct("Main") ?? pct("")
                    guard let level = [l, rr, m].compactMap({ $0 }).filter({ $0 > 0 }).min() else { continue }
                    var parts: [String] = []
                    if let l, l > 0 { parts.append(L("E \(l)%")) }
                    if let rr, rr > 0 { parts.append(L("D \(rr)%")) }
                    if let c, c > 0 { parts.append(L("Estojo \(c)%")) }
                    out.append(DeviceCharge(id: v["device_address"] as? String ?? name, name: name,
                                            icon: icon(name, v["device_minorType"] as? String ?? ""), product: product(v), percent: level,
                                            detail: parts.joined(separator: " · ")))
                }
            }
        }
        return out.sorted { $0.name < $1.name }
    }

    private static func product(_ v: [String: Any]) -> Int? {
        guard (v["device_vendorID"] as? String)?.lowercased() == "0x004c", let p = v["device_productID"] as? String else { return nil }
        return Int(p.dropFirst(2), radix: 16)
    }

    private static func icon(_ name: String, _ type: String) -> String {
        let n = name.lowercased(), t = type.lowercased()
        if n.contains("airpods max") { return "airpods.max" }
        if n.contains("airpods pro") { return "airpods.pro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("beats") { return "beats.headphones" }
        if t.contains("keyboard") || n.contains("keyboard") || n.contains("teclado") { return "keyboard.fill" }
        if t.contains("trackpad") || n.contains("trackpad") { return "rectangle.and.hand.point.up.left.filled" }
        if t.contains("mouse") || n.contains("mouse") { return "computermouse.fill" }
        if t.contains("gamepad") || n.contains("controller") || n.contains("joy-con") { return "gamecontroller.fill" }
        if t.contains("speaker") { return "hifispeaker.fill" }
        return "headphones"
    }

    private func apply(_ list: [DeviceCharge]) {
        let ids = Set(list.map(\.id))
        let on = Prefs.shared.alertBattery
        for d in list {
            let isNew = known != nil && !known!.contains(d.id)
            if d.percent > 30 { warnedLow[d.id] = nil }
            if d.percent < 95 { warnedFull.remove(d.id) }
            let step = d.percent <= 10 ? 10 : (d.percent <= 20 ? 20 : 0)
            if step > 0, step < (warnedLow[d.id] ?? 100) {
                warnedLow[d.id] = step
                if on { AlertCenter.shared.show(.battery(name: d.name, icon: d.icon, percent: d.percent, detail: L("Bateria fraca"), low: true, product: d.product)) }
            } else if isNew {
                if d.percent >= 100 { warnedFull.insert(d.id) }
                if on { AlertCenter.shared.show(.battery(name: d.name, icon: d.icon, percent: d.percent, detail: L("Conectado"), low: false, product: d.product)) }
            } else if d.percent >= 100, known != nil, warnedFull.insert(d.id).inserted {
                if on { AlertCenter.shared.show(.battery(name: d.name, icon: d.icon, percent: 100, detail: L("Carga completa"), low: false, product: d.product)) }
            } else if d.percent >= 100 { warnedFull.insert(d.id) }
        }
        known = ids
        if list != devices { devices = list }
    }

    private func readMac() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let pct = cur * 100 / max
            let plugged = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let v = DeviceCharge(id: "mac", name: "MacBook", icon: "laptopcomputer", product: DeviceArt.mac, percent: pct,
                                 detail: plugged ? (charging ? L("Carregando") : L("Na tomada")) : L("Na bateria"), charging: charging, isMac: true)
            if v != mac { mac = v }
            defer { macPrev = (pct, plugged, charging) }
            guard let p = macPrev, Prefs.shared.alertBattery else { return }
            if plugged && !p.plugged {
                AlertCenter.shared.show(.battery(name: "MacBook", icon: "bolt.fill", percent: pct, detail: L("Na tomada"), low: false, product: DeviceArt.mac))
            } else if plugged, pct >= 100, p.pct < 100 {
                AlertCenter.shared.show(.battery(name: "MacBook", icon: "laptopcomputer", percent: 100, detail: L("Carga completa"), low: false, product: DeviceArt.mac))
            } else if !plugged, let lim = [20, 10, 5].first(where: { p.pct > $0 && pct <= $0 }) {
                AlertCenter.shared.show(.battery(name: "MacBook", icon: "laptopcomputer", percent: pct,
                                                 detail: lim <= 10 ? L("Conecte o carregador") : L("Bateria fraca"), low: true, product: DeviceArt.mac))
            }
            return
        }
    }
}
