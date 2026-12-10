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
    public func signIn(open: @Sendable (URL) -> Void, transport: LichessTransport = URLSessionTransport(), userAgent: String) async throws -> String {
        let verifier = Self.codeVerifier(), state = UUID().uuidString
        let receiver = try LoopbackReceiver(state: state)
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
    private var continuation: CheckedContinuation<String, Error>?
    private let lock = NSLock()

    init(state: String) throws {
        self.state = state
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
            let body = code != nil ? "<h2>Hussar: signed in.</h2><p>You can close this tab.</p>" : "<h2>Hussar: sign-in failed.</h2>"
            let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
            if let code {
                self.lock.withLock { self.continuation?.resume(returning: code); self.continuation = nil }
            }
        }
    }
}
