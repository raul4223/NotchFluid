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
        log("iniciado, versão \(Self.currentVersion), em \(Bundle.main.bundlePath)")
        // Timers não disparam com o Mac dormindo; ao acordar, checa de novo (com folga para a rede voltar).
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                guard let self, self.autoCheck else { return }
                if let d = self.lastChecked, Date().timeIntervalSince(d) < 3 * 3600 { return }
                Task { await self.check(userInitiated: false) }
            }
        }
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
                throw NSError(domain: "Updater", code: 1, userInfo: [NSLocalizedDescriptionKey: L("GitHub respondeu com erro")])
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
            log("versão nova disponível: \(version)")
            releaseNotes = rel.body ?? ""
            status = .available(version)
            if !userInitiated && autoInstall { installWhenIdle() }
        } catch {
            log("falha ao verificar: \(error.localizedDescription)")
            status = userInitiated ? .failed(L("Não consegui verificar: \(error.localizedDescription)")) : .idle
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
        let fm = FileManager.default
        let target = Bundle.main.bundleURL
        let folder = target.deletingLastPathComponent()

        // Antes de baixar: dá para trocar o app onde ele está?
        if target.path.contains("/AppTranslocation/") {
            fail(L("O macOS está rodando o app de um local temporário (quarentena). Mova o NotchFluid para Aplicativos e rode o comando xattr do README."))
            return
        }
        guard fm.isWritableFile(atPath: folder.path) else {
            fail(L("Sem permissão para trocar o app em \(folder.path). Mova o NotchFluid para Aplicativos."))
            return
        }

        status = .downloading
        log("baixando \(latest.version)")
        do {
            let work = fm.temporaryDirectory.appendingPathComponent("NotchFluidUpdate-\(UUID().uuidString)")
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let (tmp, resp) = try await URLSession.shared.download(from: latest.asset)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw err(L("Falha ao baixar a atualização")) }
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
                  Self.isNewer(v, than: Self.currentVersion) else {
                throw err(L("O pacote baixado não é uma versão válida do NotchFluid"))
            }

            // Script que espera este processo sair, troca o app e reabre. Roda numa sessão própria
            // (setsid) para não morrer junto com o app nem com o terminal que o abriu.
            let pid = ProcessInfo.processInfo.processIdentifier
            let script = work.appendingPathComponent("swap.sh")
            let sh = """
            #!/bin/bash
            exec </dev/null >>"\(Self.logURL.path)" 2>&1
            say() { echo "$(date '+%Y-%m-%d %H:%M:%S') [troca] $*"; }
            T="\(target.path)"; NEW="\(newApp.path)"
            say "esperando o app (pid \(pid)) fechar"
            for i in $(seq 1 100); do kill -0 \(pid) 2>/dev/null || break; sleep 0.2; done
            if kill -0 \(pid) 2>/dev/null; then say "app não fechou; forçando"; kill -9 \(pid); sleep 0.5; fi
            rm -rf "$T.old"
            if mv "$T" "$T.old"; then
              if /usr/bin/ditto "$NEW" "$T"; then
                rm -rf "$T.old"; say "instalado \(v)"
              else
                rm -rf "$T"; mv "$T.old" "$T"; say "falha ao copiar; versão anterior restaurada"
              fi
            else
              say "falha ao mover o app antigo"
            fi
            /usr/bin/xattr -dr com.apple.quarantine "$T" 2>/dev/null
            for i in 1 2 3 4 5; do /usr/bin/open "$T" && { say "reaberto"; break; }; sleep 1; done
            rm -rf "\(work.path)"
            """
            try sh.write(to: script, atomically: true, encoding: .utf8)
            try spawnDetached("/bin/bash", [script.path])
            log("script de troca iniciado; saindo")
            NSApp.terminate(nil)
            // Se algo segurar o encerramento, sai mesmo assim (o script espera no máximo 20 s).
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { exit(0) }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func fail(_ m: String) {
        log("falha: \(m)")
        status = .failed(m)
    }

    /// Inicia um processo numa sessão nova, sem herdar descritores do app.
    private func spawnDetached(_ exe: String, _ args: [String]) throws {
        var attr = posix_spawnattr_t(nil as OpaquePointer?)
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        var fa = posix_spawn_file_actions_t(nil as OpaquePointer?)
        posix_spawn_file_actions_init(&fa)
        defer { posix_spawn_file_actions_destroy(&fa) }
        for fd: Int32 in [0, 1, 2] {
            posix_spawn_file_actions_addopen(&fa, fd, "/dev/null", fd == 0 ? O_RDONLY : O_WRONLY, 0)
        }
        let argv: [UnsafeMutablePointer<CChar>?] = ([exe] + args).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, exe, &fa, &attr, argv, environ)
        if rc != 0 { throw err(L("Não consegui iniciar a instalação (erro \(rc))")) }
    }

    // MARK: registro

    static let logURL: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/NotchFluid")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("updater.log")
    }()

    private func log(_ m: String) {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let line = "\(f.string(from: Date())) \(m)\n"
        let url = Self.logURL
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: url)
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
        if p.terminationStatus != 0 { throw err(L("Falha ao descompactar a atualização")) }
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
