import Foundation
import Testing
@testable import Maia
@testable import ChessCore

/// The compiled model is built by scripts/fetch-models.sh into <repo>/Models (not in git).
let modelURL: URL = {
    if let p = ProcessInfo.processInfo.environment["HUSSAR_MODELS"] { return URL(fileURLWithPath: p).appending(path: "Maia3.mlmodelc") }
    return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../../Models/Maia3.mlmodelc").standardized
}()

@Suite("Maia encoding")
struct MaiaEncodingTests {
    @Test func policyIndexMatchesUpstreamLayout() {
        // from*64+to in the side-to-move frame; black moves are mirrored (rank flip)
        #expect(MaiaEngine.policyIndex("e2e4", mirrored: false) == 12 * 64 + 28)
        #expect(MaiaEngine.policyIndex("e7e5", mirrored: true) == 12 * 64 + 28)
        // promotions: 4096 + (fromFile*8 + toFile)*4 + [q r b n]
        #expect(MaiaEngine.policyIndex("a7a8q", mirrored: false) == 4096)
        #expect(MaiaEngine.policyIndex("b7a8n", mirrored: false) == 4096 + 8 * 4 + 3)
        #expect(MaiaEngine.policyIndex("h2h1r", mirrored: true) == 4096 + (7 * 8 + 7) * 4 + 1)
    }

    @Test func blackToMoveIsMirroredAndColourSwapped() throws {
        var g = try GameState(); try g.play(uci: "e2e4")
        let snaps = MaiaEngine.snapshots(of: g)
        #expect(snaps.count == 2)
        let tokens = try MLMultiArrayFactory.tokens()
        MaiaEngine.encode(snaps, into: tokens)
        let w = 12 * MaiaEngine.history
        let p = tokens.dataPointer.bindMemory(to: Float.self, capacity: 64 * w)
        let last = (MaiaEngine.history - 1) * 12
        // current position, black to move: black's king e8 appears as own king on e1 (sq 4, plane 5)
        #expect(p[4 * w + last + 5] == 1)
        // white's pawn e4 appears as opponent pawn on e5 (sq 36, plane 6)
        #expect(p[36 * w + last + 6] == 1)
        // the oldest slots are padded with the start position (white to move: own pawn on e2)
        #expect(p[12 * w + 0 * 12 + 0] == 1)
    }
}

enum MLMultiArrayFactory {
    static func tokens() throws -> MLMultiArray { try MLMultiArray(shape: [1, 64, NSNumber(value: 12 * MaiaEngine.history)], dataType: .float32) }
}

import CoreML

@Suite("Maia parity (D3)", .enabled(if: FileManager.default.fileExists(atPath: modelURL.path)))
struct MaiaParityTests {
    struct Fixture: Decodable {
        struct Position: Decodable { let start: String; let moves: [String]; let reference_top1: [String: String] }
        let model: String; let ratings: [Int]; let positions: [Position]
    }

    @Test func topMoveAgreesWithPyTorchReference() async throws {
        let url = try #require(Bundle.module.url(forResource: "maia-parity", withExtension: "json", subdirectory: "Fixtures"))
        let fx = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let maia = try MaiaEngine(modelURL: modelURL)
        var agree = 0, total = 0
        var perRating: [Int: (Int, Int)] = [:]
        for pos in fx.positions {
            let g = try GameState(fen: pos.start, uciMoves: pos.moves)
            for r in fx.ratings {
                let mine = try await maia.topMove(for: g, rating: r)
                let ok = mine == pos.reference_top1[String(r)]
                agree += ok ? 1 : 0; total += 1
                perRating[r, default: (0, 0)].0 += ok ? 1 : 0; perRating[r, default: (0, 0)].1 += 1
            }
        }
        let pct = 100 * Double(agree) / Double(total)
        print("MAIA PARITY (\(fx.model), Swift Core ML vs PyTorch): \(agree)/\(total) = \(String(format: "%.2f", pct)) % – " +
              perRating.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.0)/\($0.value.1)" }.joined(separator: ", "))
        #expect(fx.positions.count == 200)
        #expect(pct >= 99)
    }

    @Test func sampledMovesAreLegalAndVary() async throws {
        let maia = try MaiaEngine(modelURL: modelURL)
        let g = try GameState()
        var seen = Set<String>()
        for i in 0..<40 {
            let m = try #require(try await maia.sampleMove(for: g, rating: 1200, random: Double(i) / 40))
            #expect(g.legalUCIMoves.contains(m))
            seen.insert(m)
        }
        #expect(seen.count >= 3)
        let p = try await maia.policy(for: g, rating: 1500)
        #expect(abs(p.reduce(0) { $0 + $1.probability } - 1) < 1e-6)
        #expect(["e2e4", "d2d4", "g1f3", "c2c4"].contains(p[0].uci))
    }
}
