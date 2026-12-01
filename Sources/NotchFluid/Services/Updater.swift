import AppKit
import Combine

/// Atualizações pelo GitHub Releases.
///
/// Sem Sparkle de propósito: o app é assinado ad-hoc (sem conta de desenvolvedor), e o Sparkle exige que a
/// assinatura de código da versão nova bata com a da instalada. Aqui o fluxo é simples:
/// 1. lê `releases/latest` do repositório; se a tag (ex.: `v1.2`) for maior que a versão instalada, há atualização;
/// 2. baixa o asset `NotchFluid.zip`, descompacta e confere o bundle id e a versão;
/// 3. um script curto espera o app fechar, troca o .app no lugar e abre a versão nova.
/// Arquivos baixados pelo URLSession não recebem quarentena, então o Gatekeeper não bloqueia a versão nova.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    static let repo = "raul4223/NotchFluid"
    static let assetName = "NotchFluid.zip"

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(String)
        case downloading
        case installing
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var lastChecked: Date? = UserDefaults.standard.object(forKey: "updLastChecked") as? Date
    @Published var autoCheck: Bool = UserDefaults.standard.object(forKey: "updAutoCheck") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoCheck, forKey: "updAutoCheck"); schedule() }
    }
    @Published var autoInstall: Bool = UserDefaults.standard.object(forKey: "updAutoInstall") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoInstall, forKey: "updAutoInstall") }
    }
    @Published private(set) var releaseNotes: String = ""

    /// O notch está aberto? (não reinicia no meio do uso; instala quando fechar)
    var isBusy: () -> Bool = { false }

    private var latest: (version: String, asset: URL)?
    private var timer: Timer?
    private var pendingInstall = false

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    func start() {
        schedule()
        // primeira checagem um pouco depois de abrir, para não competir com a inicialização
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.autoCheck else { return }
            Task { await self.check(userInitiated: false) }
        }
    }

    private func schedule() {
        timer?.invalidate(); timer = nil
        guard autoCheck else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.check(userInitiated: false) }
        }
    }

    // MARK: checar

    func check(userInitiated: Bool) async {
        if case .checking = status { return }
        if case .downloading = status { return }
        if case .installing = status { return }
        status = .checking
        do {
            var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("NotchFluid-Updater", forHTTPHeaderField: "User-Agent")
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode == 404 {
                status = userInitiated ? .upToDate : .idle; return   // ainda sem releases publicados
            }
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                throw NSError(domain: "Updater", code: 1, userInfo: [NSLocalizedDescriptionKey: "GitHub respondeu com erro"])
            }
            let rel = try JSONDecoder().decode(Release.self, from: data)
            lastChecked = Date()
            UserDefaults.standard.set(lastChecked, forKey: "updLastChecked")
            let version = rel.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            guard Self.isNewer(version, than: Self.currentVersion),
                  let asset = rel.assets.first(where: { $0.name == Self.assetName }),
                  let url = URL(string: asset.browser_download_url) else {
                latest = nil
                status = .upToDate
                return
            }
            latest = (version, url)
            releaseNotes = rel.body ?? ""
            status = .available(version)
            if !userInitiated && autoInstall { installWhenIdle() }
        } catch {
            status = userInitiated ? .failed("Não consegui verificar: \(error.localizedDescription)") : .idle
        }
    }

    // MARK: instalar

    /// Instala assim que o notch estiver fechado (checado a cada 30 s).
    private func installWhenIdle() {
        guard !pendingInstall else { return }
        pendingInstall = true
        func attempt() {
            if isBusy() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) { attempt() }
            } else {
                pendingInstall = false
                Task { await self.install() }
            }
        }
        attempt()
    }

    func install() async {
        guard let latest else { return }
        status = .downloading
        do {
            let fm = FileManager.default
            let work = fm.temporaryDirectory.appendingPathComponent("NotchFluidUpdate-\(UUID().uuidString)")
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let (tmp, resp) = try await URLSession.shared.download(from: latest.asset)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw err("Falha ao baixar a atualização") }
            let zip = work.appendingPathComponent("update.zip")
            try fm.moveItem(at: tmp, to: zip)

            status = .installing
            let unpacked = work.appendingPathComponent("unpacked")
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
            guard let newApp = try fm.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil)
                    .first(where: { $0.pathExtension == "app" }),
                  let b = Bundle(url: newApp),
                  b.bundleIdentifier == Bundle.main.bundleIdentifier,
                  let v = b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                  Self.isNewer(v, than: Self.currentVersion) || v == latest.version else {
                throw err("O pacote baixado não é uma versão válida do NotchFluid")
            }

            let target = Bundle.main.bundleURL
            guard fm.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
                throw err("Sem permissão para escrever em \(target.deletingLastPathComponent().path)")
            }

            // Script que espera este processo sair, troca o app e reabre.
            let script = work.appendingPathComponent("swap.sh")
            let sh = """
            #!/bin/bash
            while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
            rm -rf "\(target.path).old"
            mv "\(target.path)" "\(target.path).old" && /usr/bin/ditto "\(newApp.path)" "\(target.path)" || mv "\(target.path).old" "\(target.path)"
            rm -rf "\(target.path).old"
            /usr/bin/xattr -dr com.apple.quarantine "\(target.path)" 2>/dev/null
            open "\(target.path)"
            rm -rf "\(work.path)"
            """
            try sh.write(to: script, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [script.path]
            try p.run()
            NSApp.terminate(nil)
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    // MARK: util

    private func err(_ m: String) -> NSError { NSError(domain: "Updater", code: 2, userInfo: [NSLocalizedDescriptionKey: m]) }

    private func run(_ exe: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw err("Falha ao descompactar a atualização") }
    }

    /// Compara versões numéricas "1.2.10" > "1.2.9".
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    private struct Release: Decodable {
        let tag_name: String
        let body: String?
        let assets: [Asset]
        struct Asset: Decodable { let name: String; let browser_download_url: String }
    }
}
