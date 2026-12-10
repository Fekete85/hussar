import Foundation
import ChessCore
import Engine

/// One move of a tier-3 hint: the best move or a genuinely good alternative (design note §2.2).
public struct Candidate: Codable, Sendable, Equatable {
    public enum Rank: String, Codable, Sendable { case best, alsoGood, playable }
    public let rank: Rank
    public let purpose: MovePurpose
    /// Win-chance drop against the best line (0 for the best move). From the centipawn score
    /// (Lichess formula), not WDL: WDL saturates at 1000 in won positions and would rank every move equal.
    public let drop: Double
    public var move: MoveFact { purpose.move }

    /// Owner's decision at the [Stop]: also good < 0.05, playable < 0.10 (an inaccuracy is never shown).
    public static let alsoGoodBelow = 0.05
    public static let playableBelow = 0.10

    /// The best move and up to two alternatives from a MultiPV analysis of `game`.
    public static func select(in game: GameState, analysis: EngineAnalysis) -> [Candidate] {
        guard let best = analysis.best, !best.pv.isEmpty, let bp = MovePurpose.of(best.pv, in: game) else { return [] }
        var out = [Candidate(rank: .best, purpose: bp, drop: 0)]
        let bestMates: Bool = { if case .mate(let n) = best.score, n > 0 { true } else { false } }()
        for line in analysis.lines.dropFirst().prefix(2) {
            guard let first = line.pv.first, first != best.pv.first else { continue }
            let drop = max(0, best.score.winProbability - line.score.winProbability)
            let mates: Bool = { if case .mate(let n) = line.score, n > 0 { true } else { false } }()
            if bestMates && !mates { continue }
            guard drop < playableBelow, let p = MovePurpose.of(line.pv, in: game) else { continue }
            out.append(Candidate(rank: drop < alsoGoodBelow ? .alsoGood : .playable, purpose: p, drop: drop))
        }
        return out
    }
}

/// The tier-3 hint's facts: the candidates (grounding for their "what it does" lines).
public struct HintFacts: GroundedFacts, Codable, Sendable, Equatable {
    public let player: PieceColor
    public let candidates: [Candidate]
    public let ground: Ground

    public init(game: GameState, candidates: [Candidate]) {
        player = game.sideToMove; self.candidates = candidates
        var b = GroundBuilder(); b.board(game, hypothetical: false)
        for c in candidates {
            var after = game
            _ = try? after.play(uci: c.move.uci)
            b.board(after, hypothetical: true); b.purpose(c.purpose)
        }
        ground = b.build()
    }
}

/// A likely plan: the player's moves of the engine line with what each does (design note §2.3).
public struct PlanFacts: GroundedFacts, Codable, Sendable, Equatable {
    public let player: PieceColor
    /// The line (up to 5 plies, the player's move first).
    public let line: [MoveFact]
    /// The player's moves in the line, with their purposes.
    public let steps: [MovePurpose]
    public let ground: Ground

    public static func build(game: GameState, pv: [String]) -> PlanFacts? {
        let player = game.sideToMove
        var g = game, line: [MoveFact] = [], steps: [MovePurpose] = []
        var b = GroundBuilder(); b.board(game, hypothetical: false)
        for (i, u) in pv.prefix(5).enumerated() {
            if g.sideToMove == player, let p = MovePurpose.of(Array(pv[i...]), in: g) { steps.append(p); b.purpose(p) }
            guard let m = try? g.play(uci: u) else { break }
            line.append(MoveFact(m)); b.move(MoveFact(m)); b.board(g, hypothetical: true)
        }
        guard !steps.isEmpty else { return nil }
        return PlanFacts(player: player, line: line, steps: steps, ground: b.build())
    }
}

/// "Why my move?" and "Why that move?" (design note §2.4).
public struct WhyFacts: GroundedFacts, Codable, Sendable, Equatable {
    public enum Subject: String, Codable, Sendable { case mine, theirs }
    public let player: PieceColor
    public let subject: Subject
    public let purpose: MovePurpose
    /// Weaker own move: how bad, the opponent's refutation and what it does, the better move.
    public let severity: Severity?
    public let reply: MovePurpose?
    public let better: MovePurpose?
    /// Good own move: the natural (human-likely) alternative that is worse, and its refutation.
    public let natural: MovePurpose?
    public let naturalSeverity: Severity?
    public let naturalReply: MovePurpose?
    public let ground: Ground

    /// The owner's move `played` in `before`.
    /// - `bestLine`: engine line in `before`; `replyLine`: engine line after `played`; `drop`: expected-score drop of `played`.
    /// - `natural`/`naturalDrop`/`naturalReplyLine`: the human-likely alternative (Maia), if any.
    public static func mine(before: GameState, played: String, bestLine: [String], replyLine: [String], drop: Double,
                            natural: String? = nil, naturalDrop: Double? = nil, naturalReplyLine: [String] = []) -> WhyFacts? {
        let player = before.sideToMove
        var after = before
        guard (try? after.play(uci: played)) != nil else { return nil }
        let ownLine = bestLine.first == played ? bestLine : [played] + replyLine.prefix(2)
        guard let purpose = MovePurpose.of(ownLine, in: before) else { return nil }
        var b = GroundBuilder(); b.board(before, hypothetical: false); b.board(after, hypothetical: false); b.purpose(purpose)
        var severity: Severity?, reply: MovePurpose?, better: MovePurpose?
        var nat: MovePurpose?, natSev: Severity?, natReply: MovePurpose?
        if let sev = Severity.from(drop: drop), let best = bestLine.first, best != played {
            severity = sev
            reply = MovePurpose.of(replyLine, in: after)
            better = MovePurpose.of(bestLine, in: before)
            if let r = reply { var c = after; _ = try? c.play(uci: r.move.uci); b.board(c, hypothetical: true); b.purpose(r) }
            if let bt = better { var c = before; _ = try? c.play(uci: bt.move.uci); b.board(c, hypothetical: true); b.purpose(bt) }
        } else if let n = natural, n != played, let nd = naturalDrop, let sev = Severity.from(drop: nd),
                  let np = MovePurpose.of([n], in: before) {
            var na = before; _ = try? na.play(uci: n)
            nat = np; natSev = sev
            b.board(na, hypothetical: true); b.purpose(np)
            if let r = MovePurpose.of(naturalReplyLine, in: na) {
                natReply = r; var c = na; _ = try? c.play(uci: r.move.uci); b.board(c, hypothetical: true); b.purpose(r)
            }
        }
        return WhyFacts(player: player, subject: .mine, purpose: purpose, severity: severity, reply: reply, better: better,
                        natural: nat, naturalSeverity: natSev, naturalReply: natReply, ground: b.build())
    }

    /// The opponent's move `played` in `before`, seen from `player`'s side (no verdict, no advice).
    public static func theirs(before: GameState, played: String, player: PieceColor) -> WhyFacts? {
        var after = before
        guard (try? after.play(uci: played)) != nil, let purpose = MovePurpose.of([played], in: before) else { return nil }
        var b = GroundBuilder(); b.board(before, hypothetical: false); b.board(after, hypothetical: false); b.purpose(purpose)
        return WhyFacts(player: player, subject: .theirs, purpose: purpose, severity: nil, reply: nil, better: nil,
                        natural: nil, naturalSeverity: nil, naturalReply: nil, ground: b.build())
    }
}
