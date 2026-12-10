import Foundation
import CryptoKit
import Network
import Security

/// The Lichess token in the Keychain (never in files or logs).
public enum TokenStore {
    static let service = "hu.fekete.hussar.lichess"
    static var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "token"] }

    public static func save(_ token: String) {
        SecItemDelete(query as CFDictionary)
        var add = query; add[kSecValueData as String] = Data(token.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    public static func load() -> String? {
        var q = query; q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    public static func delete() { SecItemDelete(query as CFDictionary) }
}

/// OAuth2 PKCE with a loopback redirect (unregistered public client, as Lichess allows).
public struct LichessAuth: Sendable {
    public static let scopes = "board:play challenge:read challenge:write"
    public let base: URL
    public let clientID = "hu.fekete.hussar"

    public init(base: URL = URL(string: "https://lichess.org")!) { self.base = base }

    public static func codeVerifier() -> String {
        var b = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, b.count, &b)
        return b64url(Data(b))
    }

    public static func codeChallenge(_ verifier: String) -> String { b64url(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    public func authorizeURL(redirect: String, challenge: String, state: String) -> URL {
        var c = URLComponents(url: base.appending(path: "oauth"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "response_type", value: "code"), .init(name: "client_id", value: clientID),
                        .init(name: "redirect_uri", value: redirect), .init(name: "code_challenge_method", value: "S256"),
                        .init(name: "code_challenge", value: challenge), .init(name: "scope", value: Self.scopes),
                        .init(name: "state", value: state)]
        return c.url!
    }

    /// Full sign-in: opens the browser (via `open`), waits for the loopback redirect, exchanges the code.
    /// `iconPNG`: the app icon for the page the browser shows after the redirect.
    public func signIn(open: @Sendable (URL) -> Void, transport: LichessTransport = URLSessionTransport(), userAgent: String,
                       iconPNG: Data? = nil) async throws -> String {
        let verifier = Self.codeVerifier(), state = UUID().uuidString
        let receiver = try LoopbackReceiver(state: state, iconPNG: iconPNG)
        let redirect = "http://localhost:\(receiver.port)/"
        open(authorizeURL(redirect: redirect, challenge: Self.codeChallenge(verifier), state: state))
        let code = try await receiver.code(timeout: .seconds(600))
        var r = URLRequest(url: base.appending(path: "api/token"))
        r.httpMethod = "POST"
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents()
        c.queryItems = [.init(name: "grant_type", value: "authorization_code"), .init(name: "code", value: code),
                        .init(name: "code_verifier", value: verifier), .init(name: "redirect_uri", value: redirect),
                        .init(name: "client_id", value: clientID)]
        r.httpBody = c.percentEncodedQuery?.data(using: .utf8)
        let (d, status) = try await transport.data(for: r)
        guard status == 200, let o = try JSONSerialization.jsonObject(with: d) as? [String: Any], let token = o["access_token"] as? String else {
            throw LichessError.authFailed("token exchange HTTP \(status)")
        }
        return token
    }
}

/// A one-shot HTTP listener on 127.0.0.1 for the OAuth redirect.
final class LoopbackReceiver: @unchecked Sendable {
    let listener: NWListener
    let port: UInt16
    private let state: String
    private let iconPNG: Data?
    private var continuation: CheckedContinuation<String, Error>?
    private let lock = NSLock()

    init(state: String, iconPNG: Data? = nil) throws {
        self.state = state
        self.iconPNG = iconPNG
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: params)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { s in
            switch s { case .ready, .failed, .cancelled: ready.signal(); default: break }
        }
        // Network.framework fails a listener started without a connection handler: set it first
        // (1.1.0 set it after start, so the port stayed 0 and Lichess redirected to localhost:0)
        let box = WeakBox()
        listener.newConnectionHandler = { conn in box.receiver?.handle(conn) }
        listener.start(queue: .global())
        _ = ready.wait(timeout: .now() + 5)
        guard let p = listener.port?.rawValue, p != 0 else {
            listener.cancel()
            throw LichessError.authFailed("could not open the local sign-in port")
        }
        port = p
        box.receiver = self
    }

    private final class WeakBox: @unchecked Sendable { weak var receiver: LoopbackReceiver? }

    func code(timeout: Duration) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await withCheckedThrowingContinuation { c in self.lock.withLock { self.continuation = c } } }
            group.addTask { try await Task.sleep(for: timeout); throw LichessError.authFailed("timeout") }
            defer { group.cancelAll(); listener.cancel() }
            return try await group.next()!
        }
    }

    fileprivate func handle(_ conn: NWConnection) {
        conn.start(queue: .global())
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self else { return }
            let req = String(decoding: data ?? Data(), as: UTF8.self)
            let path = req.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            let items = URLComponents(string: "http://x" + path)?.queryItems ?? []
            let code = items.first { $0.name == "state" }?.value == state ? items.first { $0.name == "code" }?.value : nil
            let hungarian = req.lowercased().range(of: "accept-language:[^\\r\\n]*?\\bhu", options: .regularExpression) != nil
                && !(req.lowercased().range(of: "accept-language: *en", options: .regularExpression) != nil)
            let body = SignInPage.html(success: code != nil, hungarian: hungarian, iconPNG: self.iconPNG)
            let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
            if let code {
                self.lock.withLock { self.continuation?.resume(returning: code); self.continuation = nil }
            }
        }
    }
}

/// The page the browser shows after the Lichess redirect: the app's look (ivory, forest green,
/// gold), its icon, light and dark mode, English or Hungarian by the browser's language.
enum SignInPage {
    static func html(success: Bool, hungarian hu: Bool, iconPNG: Data?) -> String {
        let title = success ? (hu ? "Bejelentkeztél a Lichessbe" : "You are signed in to Lichess")
                            : (hu ? "A bejelentkezés nem sikerült" : "Sign-in did not work")
        let text = success ? (hu ? "A Huszár már eléri a fiókodat: játszhatsz, és fogadhatod a kihívásokat. Ezt a lapot nyugodtan bezárhatod, és visszatérhetsz az alkalmazásba."
                                 : "Hussar can now use your account: play, and receive challenges. You can close this tab and go back to the app.")
                           : (hu ? "Zárd be ezt a lapot, és próbáld újra a Huszárban: Lichess → Bejelentkezés."
                                 : "Close this tab and try again in Hussar: Lichess → Sign in.")
        let note = hu ? "A belépési kulcs csak a Mac kulcskarikájában van; a Lichess-játszmákban a Huszár semmilyen segítséget nem ad."
                      : "Your token stays in this Mac's keychain. In Lichess games Hussar gives no assistance of any kind."
        let icon = iconPNG.map { "<img class=\"icon\" src=\"data:image/png;base64,\($0.base64EncodedString())\" alt=\"\">" }
            ?? "<div class=\"icon fallback\">♞</div>"
        let badge = success ? "<div class=\"badge ok\">✓</div>" : "<div class=\"badge fail\">!</div>"
        return """
        <!DOCTYPE html><html lang="\(hu ? "hu" : "en")"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1"><title>Hussar – \(title)</title>
        <style>
        :root { --bg:#F4EEE1; --card:#FFFDF8; --ink:#2B2B2B; --muted:#6B6457; --forest:#2F4A3A; --gold:#C9A24A; --brick:#B5523B;
                --sq1:#F4E8D8; --sq2:#94AA8F; color-scheme: light dark; }
        @media (prefers-color-scheme: dark) { :root { --bg:#1C211E; --card:#262C28; --ink:#EEE8DC; --muted:#A9A397; --sq1:#2C332E; --sq2:#344238; } }
        * { box-sizing: border-box; }
        body { margin:0; min-height:100vh; display:grid; place-items:center; font:16px/1.5 -apple-system, "SF Pro Text", system-ui, sans-serif;
               color:var(--ink); background:var(--bg);
               background-image: conic-gradient(var(--sq1) 25%, var(--sq2) 0 50%, var(--sq1) 0 75%, var(--sq2) 0);
               background-size: 96px 96px; background-blend-mode: normal; }
        body::before { content:""; position:fixed; inset:0; background:var(--bg); opacity:.88; }
        .card { position:relative; width:min(460px, 92vw); padding:40px 36px 30px; text-align:center; background:var(--card);
                border-radius:22px; box-shadow: 0 20px 60px rgba(0,0,0,.18), 0 0 0 1px rgba(0,0,0,.05);
                animation: rise .5s cubic-bezier(.2,.8,.2,1) both; }
        .iconwrap { position:relative; width:112px; height:112px; margin:0 auto 18px; }
        .icon { width:112px; height:112px; border-radius:24px; }
        .fallback { display:grid; place-items:center; font-size:64px; background:var(--forest); color:var(--gold); }
        .badge { position:absolute; right:-8px; bottom:-8px; width:38px; height:38px; border-radius:50%; display:grid; place-items:center;
                 color:#fff; font-weight:700; font-size:20px; border:3px solid var(--card); animation: pop .4s .35s both; }
        .ok { background:var(--forest); } .fail { background:var(--brick); }
        h1 { margin:0 0 10px; font-size:24px; letter-spacing:-.01em; color:var(--forest); }
        @media (prefers-color-scheme: dark) { h1 { color:var(--gold); } }
        p { margin:0 0 14px; } .note { font-size:13px; color:var(--muted); margin-top:22px; padding-top:16px; border-top:1px solid rgba(127,127,127,.2); }
        .brand { font-weight:600; letter-spacing:.08em; text-transform:uppercase; font-size:12px; color:var(--gold); margin-bottom:6px; }
        @keyframes rise { from { opacity:0; transform: translateY(14px) scale(.98); } to { opacity:1; transform:none; } }
        @keyframes pop { from { opacity:0; transform: scale(.4); } to { opacity:1; transform:none; } }
        @media (prefers-reduced-motion: reduce) { .card, .badge { animation:none; } }
        </style></head><body>
        <main class="card"><div class="iconwrap">\(icon)\(badge)</div>
        <div class="brand">\(hu ? "Huszár" : "Hussar")</div><h1>\(title)</h1><p>\(text)</p>\(success ? "<p class=\"note\">\(note)</p>" : "")</main>
        </body></html>
        """
    }
}
