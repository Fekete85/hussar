import Foundation

/// HTTP for the Lichess client: the real one (URLSession) or a scripted stub (tests, UI tests).
public protocol LichessTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, Int)
    /// A newline-delimited JSON stream; ends when the server closes it or the task is cancelled.
    func lines(for request: URLRequest) async throws -> AsyncThrowingStream<String, Error>
}

public struct URLSessionTransport: LichessTransport {
    public let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }

    public func data(for request: URLRequest) async throws -> (Data, Int) {
        let (d, r) = try await session.data(for: request)
        return (d, (r as? HTTPURLResponse)?.statusCode ?? 0)
    }

    public func lines(for request: URLRequest) async throws -> AsyncThrowingStream<String, Error> {
        let (bytes, r) = try await session.bytes(for: request)
        let status = (r as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw LichessError.http(status) }
        return AsyncThrowingStream { cont in
            let t = Task {
                do { for try await line in bytes.lines { cont.yield(line) }; cont.finish() } catch { cont.finish(throwing: error) }
            }
            cont.onTermination = { _ in t.cancel() }
        }
    }
}

public enum LichessError: Error, Equatable {
    case http(Int)
    case rateLimited
    case offline
    case notSignedIn
    case badResponse
    case authFailed(String)
}

/// A short message for the UI; nil for a cancelled request (e.g. the seek ends when the game starts).
public func lichessErrorMessage(_ error: Error) -> String? {
    if error is CancellationError { return nil }
    if let u = error as? URLError {
        if u.code == .cancelled { return nil }
        return u.localizedDescription
    }
    if case LichessError.http(let code) = error { return "Lichess HTTP \(code)" }
    return error.localizedDescription
}
