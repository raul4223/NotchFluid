import AppKit
import SwiftUI
import IOKit.ps

// MARK: - Notificações do NotchFluid (histórico local)

struct NotchNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var icon: String          // SF Symbol ou "agent:<kind>"
    var colorHex: String
    var title: String
    var subtitle: String
    var date: Date
}

/// Histórico das notificações geradas pelo próprio app (agente terminou, timer, arquivos na Bandeja…).
final class NotificationLog: ObservableObject {
    static let shared = NotificationLog()
    @Published private(set) var items: [NotchNote] = []
    private let key = "notificationLog"

    private init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([NotchNote].self, from: d) { items = v }
    }

    func add(icon: String, color: String, title: String, subtitle: String) {
        let n = NotchNote(icon: icon, colorHex: color, title: title, subtitle: subtitle, date: Date())
        DispatchQueue.main.async {
            withAnimation(Anim.tab) { self.items.insert(n, at: 0) }
            if self.items.count > 60 { self.items.removeLast(self.items.count - 60) }
            self.save()
        }
    }
    func clear() { withAnimation(Anim.tab) { items = [] }; save() }
    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }
}

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

// MARK: - Sistema

/// CPU, memória, bateria e disco. Só amostra enquanto o módulo está visível (2 s).
final class SystemStats: ObservableObject {
    static let shared = SystemStats()
    @Published var cpu: Double = 0          // 0…1
    @Published var memory: Double = 0       // 0…1
    @Published var memoryUsedGB: Double = 0
    @Published var battery: Double? = nil   // 0…1 (nil = sem bateria)
    @Published var charging = false
    @Published var diskFree: Double = 0     // 0…1 livre
    @Published var diskFreeGB: Double = 0
    @Published var uptime: TimeInterval = 0

    private var timer: Timer?
    private var users = 0
    private var prevTicks: (UInt32, UInt32, UInt32, UInt32)?

    func acquire() { users += 1; start() }
    func release() { users = max(0, users - 1); if users == 0 { stop() } }
    private func start() {
        guard timer == nil else { return }
        sample()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.sample() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func stop() { timer?.invalidate(); timer = nil; prevTicks = nil }

    private func sample() {
        DispatchQueue.global(qos: .utility).async {
            let c = self.readCPU(), m = self.readMemory(), b = self.readBattery(), d = self.readDisk()
            DispatchQueue.main.async {
                withAnimation(Anim.tab) {
                    if let c { self.cpu = c }
                    self.memory = m.0; self.memoryUsedGB = m.1
                    self.battery = b.0; self.charging = b.1
                    self.diskFree = d.0; self.diskFreeGB = d.1
                }
                self.uptime = ProcessInfo.processInfo.systemUptime
            }
        }
    }

    private func readCPU() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        defer { prevTicks = (t.0, t.1, t.2, t.3) }
        guard let p = prevTicks else { return nil }
        let user = Double(t.0 &- p.0), sys = Double(t.1 &- p.1), idle = Double(t.2 &- p.2), nice = Double(t.3 &- p.3)
        let total = user + sys + idle + nice
        return total > 0 ? (user + sys + nice) / total : nil
    }

    private func readMemory() -> (Double, Double) {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return (0, 0) }
        let page = Double(vm_kernel_page_size)
        let used = (Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)) * page
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        return (min(used / total, 1), used / 1_073_741_824)
    }

    private func readBattery() -> (Double?, Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, false) }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return (Double(cur) / Double(max), (d[kIOPSIsChargingKey] as? Bool) ?? false)
        }
        return (nil, false)
    }

    private func readDisk() -> (Double, Double) {
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        guard let free = v?.volumeAvailableCapacityForImportantUsage, let total = v?.volumeTotalCapacity, total > 0 else { return (0, 0) }
        return (Double(free) / Double(total), Double(free) / 1_000_000_000)
    }
}

// MARK: - Downloads

/// Arquivos mais recentes de ~/Downloads (atualiza sozinho quando a pasta muda, só enquanto visível).
final class DownloadsStore: ObservableObject {
    static let shared = DownloadsStore()
    @Published private(set) var files: [URL] = []
    let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    private var source: DispatchSourceFileSystemObject?
    private var users = 0

    func acquire() { users += 1; start() }
    func release() { users = max(0, users - 1); if users == 0 { stop() } }
    private func start() {
        refresh()
        guard source == nil else { return }
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in self?.refresh() }
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s
    }
    private func stop() { source?.cancel(); source = nil }

    func refresh() {
        let folder = self.folder
        DispatchQueue.global(qos: .utility).async {
            let keys: [URLResourceKey] = [.contentModificationDateKey, .addedToDirectoryDateKey]
            let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                     options: [.skipsHiddenFiles])) ?? []
            func date(_ u: URL) -> Date {
                let v = try? u.resourceValues(forKeys: Set(keys))
                return v?.addedToDirectoryDate ?? v?.contentModificationDate ?? .distantPast
            }
            let sorted = items.map { ($0, date($0)) }.filter { !DownloadWatcher.isTemporary($0.0.lastPathComponent) }.sorted { $0.1 > $1.1 }.prefix(20).map(\.0)
            DispatchQueue.main.async { if self.files != Array(sorted) { withAnimation(Anim.tab) { self.files = Array(sorted) } } }
        }
    }
}
