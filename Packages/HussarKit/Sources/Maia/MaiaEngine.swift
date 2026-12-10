import Foundation
import CoreML
import ChessCore

/// The Maia-3 human-move model (Core ML, converted by tools/maia/convert.py; ADR-0002).
///
/// Input encoding mirrors the upstream Python (maia3/dataset.py):
/// - each of the last 8 positions (oldest first, padded with the oldest) is a 64×12 one-hot board;
///   a position with black to move is mirrored (ranks flipped, colours swapped) first;
/// - planes: pawn, knight, bishop, rook, queen, king of the side to move, then the same for the other;
/// - the policy has 64×64 from→to entries plus 256 promotions, in the side-to-move frame.
public actor MaiaEngine {
    public static let history = 8
    private let model: MLModel

    public init(modelURL: URL, computeUnits: MLComputeUnits = .all) throws {
        let config = MLModelConfiguration()
        config.computeUnits = computeUnits
        model = try MLModel(contentsOf: modelURL, configuration: config)
    }

    /// Legal moves with their probabilities (descending), for a player of `rating` facing `opponentRating`.
    public func policy(for game: GameState, rating: Int, opponentRating: Int? = nil) throws -> [(uci: String, probability: Double)] {
        let legal = game.legalUCIMoves
        guard !legal.isEmpty else { return [] }
        let tokens = try MLMultiArray(shape: [1, 64, NSNumber(value: 12 * Self.history)], dataType: .float32)
        Self.encode(Self.snapshots(of: game), into: tokens)
        let elos = try MLMultiArray(shape: [1, 2], dataType: .float32)
        elos[0] = NSNumber(value: Float(rating)); elos[1] = NSNumber(value: Float(opponentRating ?? rating))
        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["tokens": tokens, "elos": elos]))
        guard let logitsArray = out.featureValue(for: "logits")?.multiArrayValue else { throw MaiaError.badOutput }
        let logits = MLShapedArray<Float>(converting: logitsArray).scalars
        let black = game.sideToMove == .black
        let scored = legal.map { u in (u, Double(logits[Self.policyIndex(u, mirrored: black)])) }
        let maxLogit = scored.map(\.1).max()!
        let exps = scored.map { ($0.0, exp($0.1 - maxLogit)) }
        let sum = exps.reduce(0) { $0 + $1.1 }
        return exps.map { ($0.0, $0.1 / sum) }.sorted { $0.1 > $1.1 }
    }

    /// The most likely human move (argmax) – used by the parity test.
    public func topMove(for game: GameState, rating: Int) throws -> String? {
        try policy(for: game, rating: rating).first?.uci
    }

    /// A move sampled from the policy (temperature 1 = the human distribution; top-p trims the tail).
    public func sampleMove(for game: GameState, rating: Int, opponentRating: Int? = nil,
                           temperature: Double = 1.0, topP: Double = 0.97,
                           random: Double = Double.random(in: 0..<1)) throws -> String? {
        var p = try policy(for: game, rating: rating, opponentRating: opponentRating)
        guard !p.isEmpty else { return nil }
        if temperature != 1 {
            p = p.map { ($0.uci, pow($0.probability, 1 / max(temperature, 0.01))) }
            let s = p.reduce(0) { $0 + $1.probability }; p = p.map { ($0.uci, $0.probability / s) }
        }
        var kept: [(String, Double)] = [], cum = 0.0
        for m in p { kept.append((m.uci, m.probability)); cum += m.probability; if cum >= topP { break } }
        let total = kept.reduce(0) { $0 + $1.1 }
        var r = random * total
        for m in kept { r -= m.1; if r <= 0 { return m.0 } }
        return kept.last?.0
    }

    // MARK: Encoding (static, testable)

    struct Snapshot { let pieces: [Sq: BoardPiece]; let sideToMove: PieceColor }

    /// The last `history` positions, oldest first (current position last).
    static func snapshots(of game: GameState) -> [Snapshot] {
        let start = max(0, game.moves.count - (history - 1))
        guard var replay = try? GameState(fen: game.startFEN, uciMoves: Array(game.uciMoves.prefix(start))) else { return [] }
        var out = [Snapshot(pieces: replay.pieces, sideToMove: replay.sideToMove)]
        for u in game.uciMoves.dropFirst(start) {
            _ = try? replay.play(uci: u)
            out.append(Snapshot(pieces: replay.pieces, sideToMove: replay.sideToMove))
        }
        return out
    }

    static func encode(_ snaps: [Snapshot], into tokens: MLMultiArray) {
        let width = 12 * history
        let ptr = tokens.dataPointer.bindMemory(to: Float.self, capacity: 64 * width)
        ptr.initialize(repeating: 0, count: 64 * width)
        let padded = Array(repeating: snaps.first!, count: max(0, history - snaps.count)) + snaps.suffix(history)
        for (h, snap) in padded.enumerated() {
            let mirror = snap.sideToMove == .black
            for (sq, p) in snap.pieces {
                let square = mirror ? sq.index ^ 56 : sq.index
                let ownSide = mirror ? p.color == .black : p.color == .white   // after mirroring, "white" = side to move
                let plane = planeIndex(p.kind) + (ownSide ? 0 : 6)
                ptr[square * width + h * 12 + plane] = 1
            }
        }
    }

    static func planeIndex(_ k: PieceKind) -> Int {
        switch k { case .pawn: 0; case .knight: 1; case .bishop: 2; case .rook: 3; case .queen: 4; case .king: 5 }
    }

    static func policyIndex(_ uci: String, mirrored: Bool) -> Int {
        let c = Array(uci)
        var from = Sq(String(c[0...1]))!.index, to = Sq(String(c[2...3]))!.index
        if mirrored { from ^= 56; to ^= 56 }
        if c.count == 5 {
            let piece = ["q": 0, "r": 1, "b": 2, "n": 3][String(c[4])]!
            return 4096 + ((from % 8) * 8 + (to % 8)) * 4 + piece
        }
        return from * 64 + to
    }
}

public enum MaiaError: Error { case badOutput, modelMissing }
