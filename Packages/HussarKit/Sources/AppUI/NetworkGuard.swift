import Foundation

/// `-offline`: blocks every request except localhost (LM Studio), so the app behaves as with the
/// network switched off. Used by the offline test (D10).
final class NetworkGuard: URLProtocol, @unchecked Sendable {
    static func install() { URLProtocol.registerClass(NetworkGuard.self) }

    override class func canInit(with request: URLRequest) -> Bool {
        let host = request.url?.host ?? ""
        return !(host == "localhost" || host == "127.0.0.1" || host == "::1")
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    override func stopLoading() {}
}
