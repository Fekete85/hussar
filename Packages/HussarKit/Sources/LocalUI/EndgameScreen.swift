import SwiftUI
import Observation
import ChessCore
import BoardUI
import Engine
import Training
import L10n

/// Endgame drills against Stockfish (KQ–K, KR–K, king and pawn).
@MainActor
@Observable
public final class EndgameController {
    public private(set) var drill: EndgameDrill?
    public private(set) var game: GameState?
    public let board = BoardModel()
    public private(set) var thinking = false
    public private(set) var result: Bool?   // true = done, false = failed
    private let engines: Engines?
    /// UI-test hook: Stockfish's best move for the owner.
    public let testHooks: Bool
    public private(set) var hookBest: String?

    public init(engines: Engines?, testHooks: Bool = false) {
        self.engines = engines; self.testHooks = testHooks
        board.onMoveRequest = { [weak self] f, t, p in self?.move(f, t, p) }
    }

    public func start(_ d: EndgameDrill) {
        drill = d; result = nil
        game = try? GameState(fen: d.fen)
        board.orientation = .white
        if let g = game { board.show(g) }
        board.movableSide = .white
        updateHook()
    }

    private func updateHook() {
        guard testHooks, let g = game, let sf = engines?.stockfish, result == nil else { hookBest = nil; return }
        hookBest = nil
        Task { [weak self] in
            let m = try? await sf.analyse(g, depth: 16).bestMove
            if self?.game == g { self?.hookBest = m }
        }
    }

    func move(_ f: Sq, _ t: Sq, _ p: PieceKind?) {
        guard var g = game, let d = drill, result == nil, (try? g.play(from: f, to: t, promotion: p)) != nil else { return }
        game = g; board.animateLastMove(of: g)
        if check(d, g) { return }
        guard let sf = engines?.stockfish else { return }
        thinking = true; board.movableSide = nil
        Task { [weak self] in
            let best = try? await sf.analyse(g, depth: 14).bestMove
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, var cur = self.game, let best, (try? cur.play(uci: best)) != nil else { self?.thinking = false; return }
            self.thinking = false
            self.game = cur; self.board.animateLastMove(of: cur)
            if !self.check(d, cur) { self.board.movableSide = .white; self.updateHook() }
        }
    }

    private func check(_ d: EndgameDrill, _ g: GameState) -> Bool {
        if d.reached(g) { result = true; board.movableSide = nil; return true }
        if d.failed(g) { result = false; board.movableSide = nil; return true }
        return false
    }

    public var movesLeft: Int {
        guard let d = drill, let g = game else { return 0 }
        return d.moveBudget - g.moves.filter { $0.piece.color == .white }.count
    }
}

public struct EndgameScreen: View {
    @Bindable var controller: EndgameController
    public init(controller: EndgameController) { self.controller = controller }

    public var body: some View {
        HStack(alignment: .top, spacing: 20) {
            BoardView(model: controller.board)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.forest))
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            VStack(alignment: .leading, spacing: 12) {
                Text("Endgames", bundle: .l10n).font(.title3.weight(.semibold))
                ForEach(EndgameDrill.all) { d in
                    Button { controller.start(d) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LocalizedStringKey("drill." + d.id), bundle: .l10n).fontWeight(.medium)
                            Text(d.goal == .mate ? "Goal: checkmate" : "Goal: promote the pawn", bundle: .l10n).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(controller.drill == d ? Theme.gold.opacity(0.18) : Color.secondary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("drill-\(d.id)")
                }
                if controller.drill != nil {
                    Divider()
                    if let r = controller.result {
                        Label { Text(r ? "Done! Well played." : "Not this time – try again.", bundle: .l10n) }
                            icon: { Image(systemName: r ? "star.fill" : "arrow.counterclockwise") }
                            .foregroundStyle(r ? Theme.gold : Theme.brick)
                            .accessibilityIdentifier("drill-result")
                        Button { if let d = controller.drill { controller.start(d) } } label: { Text("Again", bundle: .l10n) }
                    } else {
                        Text("Moves left: \(controller.movesLeft)", bundle: .l10n).monospacedDigit()
                        if controller.thinking { ProgressView().controlSize(.small) }
                    }
                }
                Spacer()
            }
            .frame(width: 280)
        }
        .padding(24)
        .overlay(alignment: .bottomLeading) {
            if controller.testHooks {
                Text(verbatim: " ").accessibilityIdentifier("hook-best").accessibilityValue(controller.hookBest ?? "")
            }
        }
    }
}
