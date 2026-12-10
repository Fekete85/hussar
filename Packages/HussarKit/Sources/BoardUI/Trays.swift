import SwiftUI
import ChessCore
import L10n

/// The board in its frame with the captured-pieces trays above and below (design note §3.3):
/// above, what the top side has captured; below, what the bottom side has captured. A captured
/// piece flies from its square into its tray slot (Reduce Motion: it fades out, the slot fades in).
public struct BoardWithTrays: View {
    @Bindable var model: BoardModel
    let shadow: Bool
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || Motion.forced }
    /// The board's frame (with its 4 pt border) in this view; changes only on resize.
    @State private var boardFrame: CGRect = .zero

    public init(model: BoardModel, shadow: Bool = true) { self.model = model; self.shadow = shadow }

    nonisolated static let space = "board-with-trays"

    // A plain VStack: a GeometryReader around the board cost ~1 % extra frame hitches
    // (the whole window re-laid out during piece animations).
    public var body: some View {
        let l = Layout(board: boardFrame)
        VStack(spacing: Layout.gap) {
            TraySlot(model: model, top: true, layout: l)
            BoardView(model: model)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.forest))
                .shadow(color: .black.opacity(shadow ? 0.15 : 0), radius: 12, y: 6)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { boardFrame = $0 }
                .layoutPriority(1)
            TraySlot(model: model, top: false, layout: l)
        }
        .coordinateSpace(.named(Self.space))
        .overlay(alignment: .topLeading) { FlightLayer(model: model, layout: l, reduceMotion: reduceMotion) }
        .onAppear { model.showsTrays = true }
        .onDisappear { model.showsTrays = false }
    }

    /// Where the squares and tray slots are, from the board's frame.
    struct Layout {
        let board: CGRect
        static let gap: CGFloat = 6
        static let tray: CGFloat = 28
        var tray: CGFloat { Self.tray }
        var square: CGFloat { max(1, (board.width - 8) / 8) }

        func center(_ sq: Sq, _ o: PieceColor) -> CGPoint {
            let col = o == .white ? sq.file : 7 - sq.file, row = o == .white ? 7 - sq.rank : sq.rank
            return CGPoint(x: board.minX + 4 + (CGFloat(col) + 0.5) * square, y: board.minY + 4 + (CGFloat(row) + 0.5) * square)
        }

        /// The tray slot a captured piece lands in: the last of its kind in the capturer's tray.
        func slot(for victim: BoardPiece, in trays: CapturedPieces, orientation o: PieceColor) -> CGPoint {
            let capturer = victim.color.opposite
            let kinds = trays.taken(by: capturer)
            let i = kinds.lastIndex(of: victim.kind) ?? max(0, kinds.count - 1)
            let y = capturer == o ? board.maxY + Self.gap + tray / 2 : board.minY - Self.gap - tray / 2
            return CGPoint(x: board.minX + 4 + TrayRow.slotX(i, kinds, tray) + tray / 2, y: y)
        }
    }
}

/// The tray above (the top side's captures) or below the board.
struct TraySlot: View {
    let model: BoardModel
    let top: Bool
    let layout: BoardWithTrays.Layout
    var body: some View {
        let owner = top ? model.orientation.opposite : model.orientation
        TrayRow(pieces: model.trays.taken(by: owner), owner: owner, advantage: model.trays.advantage(of: owner), height: layout.tray)
            .frame(width: max(0, layout.board.width - 8), height: layout.tray, alignment: .leading)
    }
}

/// Captured pieces in flight to their trays.
struct FlightLayer: View {
    let model: BoardModel
    let layout: BoardWithTrays.Layout
    let reduceMotion: Bool
    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(model.captures) { fx in
                CaptureFlight(piece: fx.piece, start: layout.center(fx.square, model.orientation),
                              end: layout.slot(for: fx.piece, in: model.trays, orientation: model.orientation),
                              startSize: layout.square * 0.9, endSize: layout.tray, reduceMotion: reduceMotion)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One tray: small pieces sorted queen → pawn, the same kinds overlapping, and "+N" when ahead.
struct TrayRow: View {
    let pieces: [PieceKind]
    let owner: PieceColor
    let advantage: Int
    let height: CGFloat
    @Environment(\.locale) private var locale

    static func ids(_ kinds: [PieceKind]) -> [String] {
        var seen: [PieceKind: Int] = [:]
        return kinds.map { k in seen[k, default: 0] += 1; return "\(k.rawValue)-\(seen[k]!)" }
    }

    /// x of slot `i`: pieces of one kind overlap, a small gap between kinds.
    nonisolated static func slotX(_ i: Int, _ kinds: [PieceKind], _ h: CGFloat) -> CGFloat {
        var x: CGFloat = 0
        for j in 0..<i { x += kinds[j] == kinds[j + 1] ? h * 0.45 : h * 0.85 }
        return x
    }

    var body: some View {
        let victim = owner.opposite
        ZStack(alignment: .leading) {
            ZStack(alignment: .leading) {
                Color.clear.frame(width: 1, height: height)
                // stable ids ("pawn-2"): only a new capture appears, at the end of its flight
                ForEach(Array(Self.ids(pieces).enumerated()), id: \.element) { i, id in
                    Image(nsImage: PieceImages.image(BoardPiece(pieces[i], victim))).resizable().interpolation(.high)
                        .frame(width: height, height: height)
                        .offset(x: Self.slotX(i, pieces, height))
                        .transition(.asymmetric(insertion: .opacity.animation(.easeIn(duration: 0.12).delay(BoardModel.flightSeconds - 0.08)),
                                                removal: .opacity.animation(.easeOut(duration: 0.15))))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("tray-\(owner.rawValue)")
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityValue(pieces.map(\.rawValue).joined(separator: ","))
            if advantage > 0 {
                Text(verbatim: "+\(advantage)")
                    .font(.system(size: height * 0.55, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .offset(x: (pieces.isEmpty ? 0 : Self.slotX(pieces.count - 1, pieces, height) + height) + 8)
                    .accessibilityIdentifier("balance-\(owner.rawValue)")
            }
        }
    }

    private var label: String {
        let lang: NotationLanguage = L10n.code(for: locale) == "hu" ? .hungarian : .english
        let names = pieces.map { PieceNames.name($0, lang) }.joined(separator: ", ")
        return L10n.format(owner == .white ? "Captured by White: %@" : "Captured by Black: %@", locale: locale, names.isEmpty ? "–" : names)
    }
}

/// A captured piece flying on a short arc from its square into its tray slot.
struct CaptureFlight: View {
    let piece: BoardPiece
    let start: CGPoint, end: CGPoint
    let startSize: CGFloat, endSize: CGFloat
    let reduceMotion: Bool
    @State private var t: CGFloat = 0

    var body: some View {
        PieceView(piece: piece)
            .modifier(Flight(t: t, start: start, end: end, startSize: startSize, endSize: endSize, reduce: reduceMotion))
            .onAppear {
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeInOut(duration: BoardModel.flightSeconds)) { t = 1 }
            }
    }

    struct Flight: ViewModifier, Animatable {
        var t: CGFloat
        let start: CGPoint, end: CGPoint, startSize: CGFloat, endSize: CGFloat, reduce: Bool
        nonisolated var animatableData: CGFloat { get { t } set { t = newValue } }
        func body(content: Content) -> some View {
            if reduce {
                content.frame(width: startSize, height: startSize).position(start).opacity(1 - t)
            } else {
                let size = startSize + (endSize - startSize) * t
                let lift = -min(120, abs(end.y - start.y) * 0.25 + 40) * sin(.pi * t)
                content
                    .frame(width: size, height: size)
                    .position(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t + lift)
                    .opacity(t >= 1 ? 0 : 1)
            }
        }
    }
}
