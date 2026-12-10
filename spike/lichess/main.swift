// Spike: Lichess OAuth2 PKCE sign-in (loopback redirect), Keychain storage, Board API event stream.
// The token is never printed. It is revoked at the end of the spike.
import Foundation
import CryptoKit
import Network
import Security

let ua = "sakk/0.0-spike"
let clientId = "sakk-spike"
let port: UInt16 = 8765
let redirect = "http://localhost:\(port)/"

func b64url(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}
var rnd = [UInt8](repeating: 0, count: 32); _ = SecRandomCopyBytes(kSecRandomDefault, 32, &rnd)
let verifier = b64url(Data(rnd))
let challenge = b64url(Data(SHA256.hash(data: Data(verifier.utf8))))
let state = UUID().uuidString

// 1. Loopback listener for the redirect
let sema = DispatchSemaphore(value: 0)
var code: String?
let listener = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!)
listener.newConnectionHandler = { conn in
    conn.start(queue: .global())
    conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
        let req = String(decoding: data ?? Data(), as: UTF8.self)
        let path = req.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        let items = URLComponents(string: "http://x" + path)?.queryItems ?? []
        if items.first(where: { $0.name == "state" })?.value == state { code = items.first { $0.name == "code" }?.value }
        let body = code != nil ? "Signed in. You can close this tab." : "Sign-in failed."
        conn.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)".utf8), completion: .contentProcessed { _ in conn.cancel(); if code != nil { sema.signal() } })
    }
}
listener.start(queue: .global())

var auth = URLComponents(string: "https://lichess.org/oauth")!
auth.queryItems = [.init(name: "response_type", value: "code"), .init(name: "client_id", value: clientId),
                   .init(name: "redirect_uri", value: redirect), .init(name: "code_challenge_method", value: "S256"),
                   .init(name: "code_challenge", value: challenge), .init(name: "scope", value: "board:play challenge:read challenge:write"),
                   .init(name: "state", value: state)]
print("Opening browser for Lichess sign-in…")
let open = Process(); open.executableURL = URL(fileURLWithPath: "/usr/bin/open"); open.arguments = [auth.url!.absoluteString]; try open.run()
guard sema.wait(timeout: .now() + 600) == .success, let code else { print("FAIL: no authorization code within 10 min"); exit(1) }
print("PKCE: authorization code received (state matched)")

// 2. Token exchange
func request(_ url: String, method: String = "GET", form: [String: String]? = nil, token: String? = nil) async throws -> (Data, Int) {
    var r = URLRequest(url: URL(string: url)!); r.httpMethod = method
    r.setValue(ua, forHTTPHeaderField: "User-Agent")
    if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    if let form {
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents(); c.queryItems = form.map { .init(name: $0.key, value: $0.value) }
        r.httpBody = c.percentEncodedQuery!.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
    }
    let (d, resp) = try await URLSession.shared.data(for: r)
    return (d, (resp as! HTTPURLResponse).statusCode)
}
let (td, ts) = try await request("https://lichess.org/api/token", method: "POST", form: [
    "grant_type": "authorization_code", "code": code, "code_verifier": verifier, "redirect_uri": redirect, "client_id": clientId])
guard ts == 200, let tj = try JSONSerialization.jsonObject(with: td) as? [String: Any], let token = tj["access_token"] as? String else {
    print("FAIL token exchange HTTP \(ts)"); exit(1) }
print("Token exchange: HTTP 200, expires_in \(tj["expires_in"] ?? "?") s")

// 3. Keychain round trip
let kq: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "sakk-spike.lichess", kSecAttrAccount as String: "token"]
SecItemDelete(kq as CFDictionary)
var add = kq; add[kSecValueData as String] = Data(token.utf8)
let addStatus = SecItemAdd(add as CFDictionary, nil)
var get = kq; get[kSecReturnData as String] = true; var out: CFTypeRef?
let getStatus = SecItemCopyMatching(get as CFDictionary, &out)
print("Keychain: add \(addStatus == errSecSuccess ? "ok" : "\(addStatus)"), read back \(getStatus == errSecSuccess && (out as? Data) == Data(token.utf8) ? "matches" : "FAIL")")

// 4. Account + ongoing games
let (ad, as_) = try await request("https://lichess.org/api/account", token: token)
let acc = (try? JSONSerialization.jsonObject(with: ad) as? [String: Any]) ?? [:]
print("GET /api/account: HTTP \(as_), user \(acc["username"] ?? "?")")
let (pd, ps) = try await request("https://lichess.org/api/account/playing", token: token)
let pj = (try? JSONSerialization.jsonObject(with: pd) as? [String: Any]) ?? [:]
print("GET /api/account/playing: HTTP \(ps), ongoing games \((pj["nowPlaying"] as? [Any])?.count ?? 0)")

// 5. Event stream for 45 s
var er = URLRequest(url: URL(string: "https://lichess.org/api/stream/event")!)
er.setValue(ua, forHTTPHeaderField: "User-Agent"); er.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
let streamTask = Task {
    let (bytes, resp) = try await URLSession.shared.bytes(for: er)
    print("GET /api/stream/event: HTTP \((resp as! HTTPURLResponse).statusCode), connected; listening 45 s (keep-alive lines are empty)")
    var keepalive = 0
    for try await line in bytes.lines {
        if line.isEmpty { keepalive += 1; continue }
        let t = ((try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any])?["type"] ?? "?"
        print("  event: \(t)")
    }
}
try await Task.sleep(for: .seconds(45)); streamTask.cancel()
print("Event stream closed after 45 s")

// 6. Revoke + Keychain cleanup
let (_, rs) = try await request("https://lichess.org/api/token", method: "DELETE", token: token)
SecItemDelete(kq as CFDictionary)
print("Token revoked: HTTP \(rs); Keychain item deleted")
