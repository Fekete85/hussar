import Foundation
import Testing
@testable import Online
import ChessCore

/// Scripted HTTP: responses by path, with a log of requests in order.
final class MockTransport: LichessTransport, @unchecked Sendable {
    var responses: [String: [(Int, String)]] = [:]
    var streams: [String: [String]] = [:]
    var log: [URLRequest] = []
    var inFlight = 0, maxInFlight = 0
    let lock = NSLock()

    func data(for request: URLRequest) async throws -> (Data, Int) {
        let path = request.url!.path
        let r: (Int, String) = lock.withLock {
            log.append(request); inFlight += 1; maxInFlight = max(maxInFlight, inFlight)
            var list = responses[path] ?? [(404, "")]
            let first = list.removeFirst(); if !list.isEmpty { responses[path] = list }
            return first
        }
        try await Task.sleep(for: .milliseconds(5))
        lock.withLock { inFlight -= 1 }
        return (Data(r.1.utf8), r.0)
    }

    func lines(for request: URLRequest) async throws -> AsyncThrowingStream<String, Error> {
        let ls = lock.withLock { log.append(request); return streams[request.url!.path] ?? [] }
        return AsyncThrowingStream { c in ls.forEach { c.yield($0) }; c.finish() }
    }
}

final class SleepRecorder: @unchecked Sendable { var slept: [Duration] = [] }

@Suite("Lichess client (mocked HTTP)")
struct LichessClientTests {
    @Test func waitsSixtySecondsOn429ThenRetries() async throws {
        let m = MockTransport()
        m.responses["/api/account"] = [(429, ""), (200, #"{"id":"me","username":"Me"}"#)]
        let rec = SleepRecorder()
        let c = LichessClient(token: "t", transport: m, version: "1.0", sleep: { rec.slept.append($0) })
        let user = try await c.account()
        #expect(user.username == "Me")
        #expect(rec.slept == [.seconds(60)])
        #expect(m.log.count == 2)
    }

    @Test func twice429Fails() async throws {
        let m = MockTransport()
        m.responses["/api/account"] = [(429, ""), (429, "")]
        let c = LichessClient(token: "t", transport: m, sleep: { _ in })
        await #expect(throws: LichessError.rateLimited) { try await c.account() }
    }

    @Test func oneRequestAtATimeAndPlainUserAgent() async throws {
        let m = MockTransport()
        for i in 0..<5 { m.responses["/api/board/game/g\(i)/move/e2e4"] = [(200, "{}")] }
        let c = LichessClient(token: "secret", transport: m, version: "1.2.3", sleep: { _ in })
        try await withThrowingTaskGroup(of: Void.self) { g in
            for i in 0..<5 { g.addTask { try await c.move("g\(i)", uci: "e2e4") } }
            try await g.waitForAll()
        }
        #expect(m.maxInFlight == 1)
        #expect(m.log.allSatisfy { $0.value(forHTTPHeaderField: "User-Agent") == "Hussar/1.2.3" })
        #expect(m.log.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer secret" })
    }

    @Test func httpErrorsSurface() async throws {
        let m = MockTransport()
        m.responses["/api/board/game/x/move/e2e5"] = [(400, #"{"error":"illegal"}"#)]
        let c = LichessClient(token: "t", transport: m, sleep: { _ in })
        await #expect(throws: LichessError.http(400)) { try await c.move("x", uci: "e2e5") }
    }

    @Test func seekRulesAndForms() async throws {
        #expect(LichessClient.Seek.realTime(minutes: 10, increment: 0).isAllowed)       // rapid
        #expect(!LichessClient.Seek.realTime(minutes: 3, increment: 2).isAllowed)       // blitz: not for Board API seeks
        #expect(LichessClient.Seek.correspondence(days: 3).isAllowed)
        #expect(!LichessClient.Seek.correspondence(days: 4).isAllowed)
        let m = MockTransport()
        m.responses["/api/board/seek"] = [(200, "{}")]
        let c = LichessClient(token: "t", transport: m, sleep: { _ in })
        try await c.seek(.correspondence(days: 3))
        let body = String(decoding: m.log[0].httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains("days=3") && body.contains("rated=true"))
        await #expect(throws: LichessError.http(400)) { try await c.seek(.realTime(minutes: 1, increment: 0)) }
    }

    @Test func unlimitedChallengeHasNoClockAndNoDays() async throws {
        let m = MockTransport()
        m.responses["/api/challenge/friend"] = [(200, #"{"challenge":{"id":"c1"}}"#)]
        let c = LichessClient(token: "t", transport: m, sleep: { _ in })
        #expect(try await c.challenge("friend") == "c1")
        let body = String(decoding: m.log[0].httpBody ?? Data(), as: UTF8.self)
        #expect(!body.contains("clock") && !body.contains("days"))
    }

    @Test func parsesGameStreamAndEvents() throws {
        var s: OnlineGameState?
        LichessParse.gameLine(#"{"type":"gameFull","id":"g1","white":{"id":"me","name":"Me"},"black":{"id":"bob","name":"Bob"},"initialFen":"startpos","speed":"rapid","clock":{"initial":600000,"increment":5000},"state":{"type":"gameState","moves":"e2e4","wtime":600000,"btime":600000,"winc":5000,"binc":5000,"status":"started"}}"#, into: &s, me: "me")
        #expect(s?.myColor == .white && s?.moves == ["e2e4"] && s?.isMyTurn == false)
        LichessParse.gameLine(#"{"type":"gameState","moves":"e2e4 e7e5","wtime":590000,"btime":580000,"winc":5000,"binc":5000,"status":"started"}"#, into: &s, me: "me")
        #expect(s?.isMyTurn == true && s?.clock?.black == .milliseconds(580_000))
        #expect(try s?.game().sanMoves == ["e4", "e5"])
        LichessParse.gameLine(#"{"type":"gameState","moves":"e2e4 e7e5","status":"resign","winner":"black"}"#, into: &s, me: "me")
        #expect(s?.isOver == true && s?.winner == .black)
        #expect(LichessParse.event(#"{"type":"gameStart","game":{"gameId":"g1"}}"#) == .gameStart(id: "g1"))
        #expect(LichessParse.event(#"{"type":"challenge","challenge":{"id":"c9","challenger":{"name":"Bob"},"speed":"correspondence","rated":false,"timeControl":{"type":"unlimited"}}}"#)
            == .challenge(id: "c9", from: "Bob", speed: "correspondence", rated: false, unlimited: true))
        #expect(LichessParse.event("") == nil)
        let playing = LichessParse.playing(Data(#"{"nowPlaying":[{"gameId":"a","isMyTurn":true,"color":"black","speed":"correspondence","opponent":{"username":"Bob"},"fen":"x"}]}"#.utf8))
        #expect(playing.first?.isMyTurn == true && playing.first?.color == .black)
    }

    @Test func pkceMatchesRFC7636() {
        #expect(LichessAuth.codeChallenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let url = LichessAuth().authorizeURL(redirect: "http://localhost:1/", challenge: "c", state: "s").absoluteString
        #expect(url.contains("code_challenge_method=S256") && url.contains("board:play"))
    }
}

@Suite("New game, same time control")
struct SameTimeControlTests {
    func state(initial: Int?, inc: Int, days: Int?) -> OnlineGameState {
        var s = OnlineGameState(id: "x", white: "a", black: "b", myColor: .white, initialFEN: GameState.standardFEN, moves: [], status: "mate",
                                winner: .white, clock: initial.map { _ in OnlineClock(white: .zero, black: .zero, increment: .seconds(inc)) },
                                daysPerTurn: days, speed: "", drawOffer: nil)
        s.initialSeconds = initial
        return s
    }

    @Test func seeksTheSameTimeControlWhenTheBoardAPIAllowsIt() {
        #expect(state(initial: 600, inc: 5, days: nil).sameTimeControlSeek == .realTime(minutes: 10, increment: 5))
        #expect(state(initial: 1800, inc: 20, days: nil).sameTimeControlSeek == .realTime(minutes: 30, increment: 20))
        #expect(state(initial: nil, inc: 0, days: 3).sameTimeControlSeek == .correspondence(days: 3))
        // blitz and unlimited cannot be sought through the Board API
        #expect(state(initial: 180, inc: 2, days: nil).sameTimeControlSeek == nil)
        #expect(state(initial: nil, inc: 0, days: nil).sameTimeControlSeek == nil)
    }
}

@Suite("Sign-in loopback")
struct LoopbackTests {
    /// 1.1.0 regression: the listener never became ready, the redirect went to localhost:0.
    @Test func listensOnARealPortAndReturnsTheCode() async throws {
        let r = try LoopbackReceiver(state: "s1")
        #expect(r.port != 0)
        async let code = r.code(timeout: .seconds(10))
        let (data, _) = try await URLSession.shared.data(from: URL(string: "http://localhost:\(r.port)/?code=abc&state=s1")!)
        let page = String(decoding: data, as: UTF8.self)
        #expect(page.contains("signed in to Lichess") || page.contains("Bejelentkeztél a Lichessbe"))
        #expect(try await code == "abc")
    }
}

@Suite("Signed-in page")
struct SignInPageTests {
    @Test func languageAndOutcome() throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let hu = SignInPage.html(success: true, hungarian: true, iconPNG: png)
        #expect(hu.contains("Bejelentkeztél a Lichessbe") && hu.contains("data:image/png;base64,") && hu.contains("prefers-color-scheme: dark"))
        let en = SignInPage.html(success: false, hungarian: false, iconPNG: nil)
        #expect(en.contains("Sign-in did not work") && en.contains("♞"))
        if let dir = ProcessInfo.processInfo.environment["HUSSAR_DUMP_PAGE"] {   // visual check
            let icon = try? Data(contentsOf: URL(fileURLWithPath: dir + "/icon.png"))
            for (name, ok, h) in [("ok-hu", true, true), ("ok-en", true, false), ("fail-en", false, false)] {
                try SignInPage.html(success: ok, hungarian: h, iconPNG: icon).write(toFile: "\(dir)/\(name).html", atomically: true, encoding: .utf8)
            }
        }
    }
}

@Suite("Finished Lichess game → review record")
struct FinishedRecordTests {
    func state(_ status: String, winner: PieceColor?) -> OnlineGameState {
        OnlineGameState(id: "abc", white: "me", black: "you", myColor: .white, initialFEN: GameState.standardFEN,
                        moves: ["e2e4", "e7e5"], status: status, winner: winner, clock: nil, daysPerTurn: 3, speed: "correspondence", drawOffer: nil)
    }

    @Test func onlyAFinishedGameHasARecord() {
        #expect(state("started", winner: nil).finishedRecord == nil)       // never during the game
        #expect(state("aborted", winner: nil).finishedRecord == nil)
        let r = state("mate", winner: .black).finishedRecord
        #expect(r?.outcome == .checkmate(winner: .black) && r?.mode == .lichess && r?.opponentName == "you" && r?.uciMoves.count == 2)
        #expect(r?.id == GameRecord.lichessID("abc"))                    // same id as the later PGN import
        #expect(state("resign", winner: .white).finishedRecord?.outcome == .resigned(winner: .white))
        #expect(state("draw", winner: nil).finishedRecord?.outcome == .drawAgreed)
    }

    @Test func cancelledRequestsAreNotErrors() {
        #expect(lichessErrorMessage(URLError(.cancelled)) == nil)
        #expect(lichessErrorMessage(CancellationError()) == nil)
        #expect(lichessErrorMessage(URLError(.notConnectedToInternet)) != nil)
    }
}
