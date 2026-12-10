import Foundation
import Testing
@testable import Training
import ChessCore
import Engine

let modelsDir: URL = {
    if let p = ProcessInfo.processInfo.environment["HUSSAR_MODELS"] { return URL(fileURLWithPath: p) }
    return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../../Models").standardized
}()
let dbURL = modelsDir.appending(path: "puzzles.sqlite")
let sfURL = modelsDir.appending(path: "stockfish")

@Suite("Spaced repetition")
struct SRTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 0)

    @Test func goodAnswersGrowTheInterval() {
        var s = SpacedRepetition.State(due: t0)
        s = SpacedRepetition.review(s, grade: .good, now: t0); #expect(s.intervalDays == 1)
        s = SpacedRepetition.review(s, grade: .good, now: t0); #expect(s.intervalDays == 3)
        s = SpacedRepetition.review(s, grade: .good, now: t0); #expect(s.intervalDays == 8)
        #expect(s.due == t0.addingTimeInterval(8 * 86_400))
    }

    @Test func aMissResetsAndLowersEase() {
        var s = SpacedRepetition.State(intervalDays: 20, ease: 2.5, reps: 4, due: t0)
        s = SpacedRepetition.review(s, grade: .again, now: t0)
        #expect(s.intervalDays == 1 && s.reps == 0 && s.lapses == 1 && s.ease < 2.5)
        #expect(s.ease >= 1.3)
    }

    @Test func gradesFromTheAttempt() {
        #expect(SpacedRepetition.grade(solved: false, seconds: 5) == .again)
        #expect(SpacedRepetition.grade(solved: true, seconds: 10) == .easy)
        #expect(SpacedRepetition.grade(solved: true, seconds: 40) == .good)
        #expect(SpacedRepetition.grade(solved: true, seconds: 200) == .hard)
    }
}

@Suite("Puzzle session")
struct PuzzleSessionTests {
    // a mate-in-one style puzzle: opponent blunders the back rank, solver mates
    let p = Puzzle(id: "t1", fen: "6k1/5ppp/8/8/8/8/5PPP/R5K1 b - - 0 1", moves: ["g8h8", "a1a8"], rating: 800, themes: ["mateIn1"])

    @Test func solvingAndFailing() throws {
        var s = try PuzzleSession(p)
        #expect(s.solver == .white)
        #expect(s.game.lastMove?.uci == "g8h8")
        var wrong = s
        #expect(wrong.attempt("a1a7").correct == false && wrong.result == .failed)
        #expect(s.attempt("a1a8").correct && s.result == .solved)
    }

    @Test func longerLineWithReplies() throws {
        let q = Puzzle(id: "t2", fen: "r3k3/8/8/3N4/8/8/8/4K3 b - - 0 1", moves: ["e8f8", "d5c7", "f8e7", "c7a8"], rating: 900, themes: ["fork"])
        var s = try PuzzleSession(q)
        let r = s.attempt("d5c7")
        #expect(r.correct && r.reply == "f8e7" && s.result == .inProgress)
        #expect(s.attempt("c7a8").correct && s.result == .solved)
    }

    @Test func ownMistakeCard() throws {
        var s = try PuzzleSession(fen: "4k3/8/8/3q4/8/8/8/3QK3 w - - 0 1", solution: ["d1d5"], id: "mistake-x")
        #expect(s.attempt("d1d5").correct && s.result == .solved)
    }
}

@Suite("Puzzle database", .enabled(if: FileManager.default.fileExists(atPath: dbURL.path)))
struct PuzzleDatabaseTests {
    @Test func filtersByThemeAndLevelAndEveryPuzzlePlays() throws {
        let store = try PuzzleStore(url: dbURL)
        #expect(store.count > 300_000)
        let forks = store.puzzles(theme: "fork", rating: 900...1100, limit: 25)
        #expect(forks.count == 25)
        #expect(forks.allSatisfy { $0.themes.contains("fork") && (900...1100).contains($0.rating) })
        // each puzzle's full solution is legal and the solver can solve it
        for p in forks {
            var s = try PuzzleSession(p)
            var i = 1
            while s.result == .inProgress, i < p.moves.count { _ = s.attempt(p.moves[i]); i += 2 }
            #expect(s.result == .solved, "puzzle \(p.id)")
        }
        let ids = Set(forks.map(\.id))
        #expect(store.puzzles(theme: "fork", rating: 900...1100, exclude: ids, limit: 5).allSatisfy { !ids.contains($0.id) })
    }

    @Test func openingNames() throws {
        let book = OpeningBook(store: try PuzzleStore(url: dbURL))
        let italian = book.name(for: ["e4", "e5", "Nf3", "Nc6", "Bc4", "Bc5"])
        #expect(italian?.name.contains("Italian") == true)
        #expect(book.name(for: ["e4", "c5"])?.name.contains("Sicilian") == true)
        #expect(book.name(for: []) == nil)
    }
}

@Suite("Calibration")
struct CalibrationTests {
    @Test func solvingMoreRaisesTheEstimate() {
        let all = Calibration.puzzleRatings.map { ($0, true) }, none = Calibration.puzzleRatings.map { ($0, false) }
        let hi = Calibration.estimate(prior: 1000, results: all), lo = Calibration.estimate(prior: 1000, results: none)
        #expect(hi > 1250 && lo < 850)
        #expect(Calibration.prior(.newcomer) < Calibration.prior(.regular))
    }
}

@Suite("Endgame drills", .enabled(if: FileManager.default.isExecutableFile(atPath: sfURL.path)))
struct EndgameDrillTests {
    @Test func everyDrillIsWinnableForWhite() async throws {
        let sf = StockfishEngine(executable: sfURL, threads: 2)
        for d in EndgameDrill.all {
            let a = try await sf.analyse(fen: d.fen, depth: 22)
            let score = try #require(a.best?.score)
            print("DRILL \(d.id): \(score)")
            #expect(score.centipawns > 150, "\(d.id) is not clearly winning: \(score)")
        }
        await sf.shutdown()
    }

    @Test func goalsAndFailure() throws {
        let kq = EndgameDrill.all[0]
        var g = try GameState(fen: "7k/8/6K1/8/8/8/8/5Q2 w - - 0 1")
        try g.play(uci: "f1f8")
        #expect(kq.reached(g))
        let kp = EndgameDrill.all[2]
        var p = try GameState(fen: "8/4P3/8/8/8/k7/8/4K3 w - - 0 1")
        try p.play(uci: "e7e8q")
        #expect(kp.reached(p) && !kp.failed(p))
    }
}
