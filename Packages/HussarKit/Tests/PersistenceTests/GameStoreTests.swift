import Foundation
import Testing
import ChessCore
@testable import Persistence

@MainActor
@Suite("Persistence")
struct GameStoreTests {
    @Test func openGameNotesAndCoachSurviveARelaunch() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "hussar-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        var rec = GameRecord(mode: .learn, uciMoves: ["e2e4", "c7c5", "g1f3"], opponentName: "Maia", opponentRating: 1200)
        do {
            let store = try GameStore(url: dir)
            try store.save(rec, isOpen: true)
            try store.addNote("My plan: open the d-file", gameID: rec.id, date: Date(timeIntervalSince1970: 1))
            try store.appendCoach(.owner, text: "Why Nf3?", gameID: rec.id, language: "en", source: "owner", date: Date(timeIntervalSince1970: 2))
            try store.appendCoach(.coach, text: "It develops a piece.", gameID: rec.id, language: "en", source: "template", date: Date(timeIntervalSince1970: 3))
            rec.uciMoves.append("d7d6")
            try store.save(rec, isOpen: true) // autosave after the next move
        }
        // "relaunch": a new store on the same file
        let store = try GameStore(url: dir)
        let open = try #require(try store.openGame())
        #expect(open == rec)
        #expect(try open.state().sanMoves == ["e4", "c5", "Nf3", "d6"])
        #expect(try store.notes(gameID: rec.id).map(\.text) == ["My plan: open the d-file"])
        #expect(try store.coachMessages(gameID: rec.id).map(\.text) == ["Why Nf3?", "It develops a piece."])
    }

    @Test func onlyOneGameIsOpen() throws {
        let store = try GameStore(inMemory: true)
        let a = GameRecord(mode: .learn), b = GameRecord(mode: .practice)
        try store.save(a, isOpen: true)
        try store.save(b, isOpen: true)
        #expect(try store.openGame()?.id == b.id)
        #expect(try store.recentGames().count == 2)
        try store.closeAll()
        #expect(try store.openGame() == nil)
    }
}
