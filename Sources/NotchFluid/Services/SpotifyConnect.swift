import SwiftUI
import AppKit
import CryptoKit
import Network
import Security

struct SpotifyDevice: Identifiable, Equatable {
    let id: String
    let name: String
    let type: String
    let active: Bool
    let volume: Double?
    var icon: String {
        switch type.lowercased() {
        case "computer": "laptopcomputer"
        case "smartphone": "iphone"
        case "tablet": "ipad"
        case "tv", "castvideo", "stb": "tv"
        case "automobile": "car.fill"
        case "gameconsole": "gamecontroller.fill"
        default: "hifispeaker.fill"
        }
    }
}

/// Spotify Connect pela API oficial: aparelhos da conta (Echo, TV, celular…) e a fila na ordem certa, mesmo no aleatório.
/// Opcional. Cada pessoa usa o próprio Client ID (o Spotify limita quantas contas um app pequeno atende).
/// Login com PKCE no navegador: a senha nunca passa pelo NotchFluid; o acesso fica nas Chaves deste Mac.
final class SpotifyConnect: ObservableObject {
    static let shared = SpotifyConnect()
    static let port: UInt16 = 43821
    static let redirect = "http://127.0.0.1:\(port)/callback"
    enum State: Equatable { case off, waiting, on, failed(String) }

    @Published private(set) var state: State = .off
    @Published private(set) var devices: [SpotifyDevice] = []
    @Published private(set) var problem: String?
    @Published var clientID: String { didSet { UserDefaults.standard.set(clientID, forKey: "spotifyClientID") } }
    var connected: Bool { state == .on }

    private let q = DispatchQueue(label: "nf.spotify", qos: .userInitiated)
    // só na fila q
    private var access = ""
    private var expires = Date.distantPast
    private var blockedUntil = Date.distantPast
    private var listener: NWListener?
    private var timer: Timer?
    private var users = 0

    // teste: servidor falso neste Mac, sem mexer nas Chaves
    private static let fake: String? = CommandLine.arguments.firstIndex(of: "--spotify-base").map { CommandLine.arguments[$0 + 1] }.flatMap { $0.hasPrefix("http://127.0.0.1:") ? $0 : nil }
    private static var api: String { (fake ?? "https://api.spotify.com") + "/v1" }
    private static var accounts: String { fake ?? "https://accounts.spotify.com" }
    private var memory = ""

    private init() {
        clientID = UserDefaults.standard.string(forKey: "spotifyClientID") ?? ""
        if Self.fake != nil { memory = "teste" }
        if !clientID.isEmpty, hasToken { state = .on }
    }

    // MARK: login

    func connect() {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.count == 32, id.allSatisfy(\.isHexDigit) else { state = .failed(L("O Client ID tem 32 letras e números. Confira se copiou inteiro.")); return }
        clientID = id
        state = .waiting
        let verifier = Self.random(64), key = Self.random(24)
        q.async {
            self.listener?.cancel()
            let par = NWParameters.tcp
            par.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)       // só este Mac
            par.allowLocalEndpointReuse = true
            guard let l = try? NWListener(using: par) else { self.fail(L("A porta \(Self.port) está ocupada por outro app.")); return }
            self.listener = l
            l.newConnectionHandler = { c in self.answer(c, id: id, verifier: verifier, key: key) }
            l.stateUpdateHandler = { s in
                if case .failed = s { self.fail(L("A porta \(Self.port) está ocupada por outro app.")) }
                if case .ready = s {
                    var u = URLComponents(string: Self.accounts + "/authorize")!
                    let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
                        .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
                    u.queryItems = [.init(name: "client_id", value: id), .init(name: "response_type", value: "code"), .init(name: "redirect_uri", value: Self.redirect),
                                    .init(name: "scope", value: "user-read-playback-state user-modify-playback-state"), .init(name: "state", value: key),
                                    .init(name: "code_challenge_method", value: "S256"), .init(name: "code_challenge", value: challenge)]
                    if Self.fake != nil { print("login", u.url!); fflush(stdout) } else { DispatchQueue.main.async { NSWorkspace.shared.open(u.url!) } }
                }
            }
            l.start(queue: self.q)
            self.q.asyncAfter(deadline: .now() + 300) { if self.listener === l { self.fail(L("O login demorou demais. Tente de novo.")) } }
        }
    }

    func cancel() { q.async { self.listener?.cancel(); self.listener = nil }; state = .off }

    func disconnect() {
        q.async { self.listener?.cancel(); self.listener = nil; self.access = ""; self.save(nil) }
        state = .off; devices = []; problem = nil
    }

    private func answer(_ c: NWConnection, id: String, verifier: String, key: String) {
        c.start(queue: q)
        c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { d, _, _, _ in
            let line = d.flatMap { String(data: $0, encoding: .utf8) }?.components(separatedBy: "\r\n").first ?? ""
            let part = line.components(separatedBy: " ")
            let u = part.count > 1 && part[0] == "GET" ? URLComponents(string: "http://127.0.0.1" + part[1]) : nil
            func item(_ n: String) -> String? { u?.queryItems?.first { $0.name == n }?.value }
            // qualquer página pode bater nesta porta: só vale o pedido com a chave deste login
            guard u?.path == "/callback", item("state") == key else { self.reply(c, "404 Not Found", L("Nada aqui.")); return }
            self.listener?.cancel(); self.listener = nil
            guard let code = item("code") else { self.reply(c, "200 OK", L("Login cancelado. Pode fechar esta aba.")); self.fail(L("O login foi cancelado.")); return }
            let ok = self.token(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect, "client_id": id, "code_verifier": verifier])
            self.reply(c, "200 OK", ok ? L("Spotify conectado ao NotchFluid. Pode fechar esta aba.") : L("Não deu certo. Volte ao NotchFluid e tente de novo."))
            if ok { DispatchQueue.main.async { self.state = .on; self.problem = nil; self.refresh() } } else { self.fail(L("O Spotify recusou o login. Confira o Client ID e o endereço de retorno.")) }
        }
    }
    private func reply(_ c: NWConnection, _ status: String, _ text: String) {
        let b = "<!doctype html><meta charset=utf-8><title>NotchFluid</title><body style='font:17px -apple-system;background:#111;color:#fff;display:grid;place-items:center;height:90vh'>\(text)"
        c.send(content: Data("HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(b.utf8.count)\r\nConnection: close\r\n\r\n\(b)".utf8),
               completion: .contentProcessed { _ in c.cancel() })
    }
    private func fail(_ m: String) {
        listener?.cancel(); listener = nil
        DispatchQueue.main.async { self.state = .failed(m) }
    }
    private static func random(_ n: Int) -> String {
        let a = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        var g = SystemRandomNumberGenerator()
        return String((0..<n).map { _ in a.randomElement(using: &g)! })
    }

    // MARK: aparelhos

    func acquire() {
        users += 1
        guard users == 1 else { return }
        refresh()
        let t = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    func release() { users = max(0, users - 1); if users == 0 { timer?.invalidate(); timer = nil } }

    func refresh() {
        guard connected else { return }
        q.async {
            let (s, o) = self.call("GET", "/me/player/devices")
            guard s == 200 else { self.report(s); return }
            let list = ((o?["devices"] as? [[String: Any]]) ?? []).compactMap { d -> SpotifyDevice? in
                guard let id = d["id"] as? String, let n = d["name"] as? String, d["is_restricted"] as? Bool != true else { return nil }
                let vol = d["supports_volume"] as? Bool == false ? nil : (d["volume_percent"] as? Int).map { Double($0) / 100 }
                return SpotifyDevice(id: id, name: n, type: d["type"] as? String ?? "", active: d["is_active"] as? Bool ?? false, volume: vol)
            }
            DispatchQueue.main.async { self.problem = nil; if self.devices != list { withAnimation(Anim.tab) { self.devices = list } } }
        }
    }

    func select(_ d: SpotifyDevice) {
        guard !d.active else { return }
        Haptics.tap()
        devices = devices.map { SpotifyDevice(id: $0.id, name: $0.name, type: $0.type, active: $0.id == d.id, volume: $0.volume) }
        q.async {
            let (s, _) = self.call("PUT", "/me/player", body: ["device_ids": [d.id]])
            if !(200..<300).contains(s) { self.report(s) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.refresh() }
        }
    }
    func setVolume(_ v: Double, of d: SpotifyDevice) {
        guard let id = d.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return }
        q.async {
            let (s, _) = self.call("PUT", "/me/player/volume?volume_percent=\(Int((min(max(v, 0), 1) * 100).rounded()))&device_id=\(id)")
            if !(200..<300).contains(s) { self.report(s) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.refresh() }
        }
    }

    /// Toca pela conta conectada. `uris` = faixas em ordem; `context` = um álbum. Chamar fora da main.
    func play(uris: [String] = [], context: String? = nil) -> Bool {
        guard connected else { return false }
        return q.sync { (200..<300).contains(call("PUT", "/me/player/play", body: context.map { ["context_uri": $0] } ?? ["uris": uris]).0) }
    }

    /// As próximas músicas, na ordem em que vão tocar. Chamar fora da main.
    func queue(after title: String) -> [QueueItem]? {
        q.sync {
            for wait in [0.0, 1.2] {                             // a API demora um instante para saber que a música mudou
                if wait > 0 { Thread.sleep(forTimeInterval: wait) }
                let (s, o) = call("GET", "/me/player/queue")
                guard s == 200, let list = o?["queue"] as? [[String: Any]] else { return nil }
                if wait == 0, let n = (o?["currently_playing"] as? [String: Any])?["name"] as? String, n.lowercased() != title.lowercased() { continue }
                return Self.items(list)
            }
            return nil
        }
    }
    static func items(_ list: [[String: Any]]) -> [QueueItem] {
        list.enumerated().compactMap { i, t in
            guard let n = t["name"] as? String else { return nil }
            let by = (t["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ") ?? (t["show"] as? [String: Any])?["name"] as? String ?? ""
            let img = ((t["album"] as? [String: Any])?["images"] ?? t["images"]) as? [[String: Any]]
            return QueueItem(id: "s\(i)" + (t["uri"] as? String ?? n), offset: i + 1, title: n, artist: by, artwork: nil, image: (img?.last?["url"] as? String).flatMap(URL.init(string:)))
        }
    }

    // MARK: rede (na fila q)

    private func report(_ s: Int) {
        let m: String? = switch s {
        case 401: L("O acesso ao Spotify venceu. Conecte de novo em Ajustes › Música.")
        case 403: L("O Spotify recusou. Trocar de aparelho exige conta Premium.")
        case 404: L("Esse aparelho não está respondendo.")
        case 429: L("O Spotify pediu uma pausa. Tente daqui a pouco.")
        default: L("Sem resposta do Spotify.")
        }
        DispatchQueue.main.async { self.problem = m; if s == 401 { self.state = .off; self.devices = [] } }
    }

    private func call(_ method: String, _ path: String, body: [String: Any]? = nil) -> (Int, [String: Any]?) {
        if Date() < blockedUntil { return (429, nil) }
        for turn in 0..<2 {
            if Date() > expires.addingTimeInterval(-30) || access.isEmpty, let e = renew() { return (e, nil) }
            var r = URLRequest(url: URL(string: Self.api + path)!)
            r.httpMethod = method
            r.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
            if let body { r.httpBody = try? JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
            let (s, d, h) = Self.send(r)
            if s == 401, turn == 0 { access = ""; continue }
            if s == 429 { blockedUntil = Date().addingTimeInterval(max(5, Double(h?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30)) }
            return (s, d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        }
        return (401, nil)
    }

    /// nil = deu certo. 401 só quando o próprio Spotify diz que o acesso não vale mais; sem rede, o acesso continua guardado.
    private func renew() -> Int? {
        guard let t = load() else { return 401 }
        var status = 0
        if token(["grant_type": "refresh_token", "refresh_token": t, "client_id": UserDefaults.standard.string(forKey: "spotifyClientID") ?? ""], &status) { return nil }
        if status == 400 { save(nil); return 401 }
        return status
    }
    private func token(_ f: [String: String]) -> Bool { var s = 0; return token(f, &s) }
    private func token(_ f: [String: String], _ status: inout Int) -> Bool {
        var r = URLRequest(url: URL(string: Self.accounts + "/api/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(f.map { $0 + "=" + ($1.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "") }.joined(separator: "&").utf8)
        let (s, d, _) = Self.send(r)
        status = s
        guard s == 200, let d, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let a = o["access_token"] as? String else { return false }
        access = a
        expires = Date().addingTimeInterval((o["expires_in"] as? Double) ?? 3600)
        if let n = o["refresh_token"] as? String { save(n) }             // o antigo para de valer quando vem um novo
        return true
    }
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        return URLSession(configuration: c)
    }()
    private static func send(_ r: URLRequest) -> (Int, Data?, HTTPURLResponse?) {
        let sem = DispatchSemaphore(value: 0)
        var out: (Int, Data?, HTTPURLResponse?) = (0, nil, nil)
        session.dataTask(with: r) { d, resp, _ in
            if let h = resp as? HTTPURLResponse { out = (h.statusCode, d, h) }
            sem.signal()
        }.resume()
        sem.wait()
        return out
    }

    // MARK: Chaves

    private static let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "NotchFluid Spotify", kSecAttrAccount as String: "refresh"]
    /// Pergunta só se existe, sem abrir o conteúdo.
    private var hasToken: Bool { Self.fake != nil || SecItemCopyMatching(Self.item as CFDictionary, nil) == errSecSuccess }
    private func load() -> String? {
        if Self.fake != nil { return memory.isEmpty ? nil : memory }
        var o: CFTypeRef?
        var k = Self.item; k[kSecReturnData as String] = true
        guard SecItemCopyMatching(k as CFDictionary, &o) == errSecSuccess, let d = o as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    private func save(_ t: String?) {
        if Self.fake != nil { memory = t ?? ""; return }
        guard let t else { SecItemDelete(Self.item as CFDictionary); return }
        let v = [kSecValueData as String: Data(t.utf8)]
        if SecItemUpdate(Self.item as CFDictionary, v as CFDictionary) == errSecItemNotFound {
            SecItemAdd(Self.item.merging(v) { $1 } as CFDictionary, nil)
        }
    }
}
