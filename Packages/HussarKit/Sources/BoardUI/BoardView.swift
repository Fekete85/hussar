import SwiftUI
import AppKit
import ChessCore

/// The one Hussar theme (docs/design/style-guide.md). Board and pieces never change with dark mode.
public enum Theme {
    public static let lightSquare = Color(hex: 0xF4E8D8)
    public static let darkSquare = Color(hex: 0x94AA8F)
    public static let ivory = Color(hex: 0xF4EEE1)
    public static let forest = Color(hex: 0x2F4A3A)
    public static let sage = Color(hex: 0x9DB39A)
    public static let brick = Color(hex: 0xB5523B)
    public static let gold = Color(hex: 0xC9A24A)
    public static let charcoal = Color(hex: 0x2B2B2B)
}

public extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// Vector piece images from the bundled SVGs (NSImage keeps them as vectors, so they stay sharp).
@MainActor
public enum PieceImages {
    private static var cache: [BoardPiece: NSImage] = [:]
    public static func image(_ p: BoardPiece) -> NSImage {
        if let i = cache[p] { return i }
        let name = "\(p.color == .white ? "w" : "b")-\(p.kind.rawValue)"
        let url = Bundle.module.url(forResource: name, withExtension: "svg", subdirectory: "Pieces")
            ?? Bundle.module.url(forResource: name, withExtension: "svg")
        let img = url.flatMap(NSImage.init(contentsOf:)) ?? NSImage()
        cache[p] = img
        return img
    }
}

extension NotationLanguage {
    init(locale: Locale) { self = locale.language.languageCode?.identifier == "hu" ? .hungarian : .english }
}

public struct BoardView: View {
    @Bindable var model: BoardModel
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || Motion.forced }
    @Environment(\.locale) private var locale
    @State private var drag: (id: Int, from: Sq, location: CGPoint)?
    @State private var shake: CGFloat = 0
    @AppStorage("showCoordinates") private var coordinatesSetting = true

    public init(model: BoardModel) { self.model = model }

    private var moveAnimation: Animation { Motion.move(reduce: reduceMotion) }

    public var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let s = side / 8
            ZStack(alignment: .topLeading) {
                squares(s)
                if let k = model.checkSquare {
                    CheckGlow(reduceMotion: reduceMotion)
                        .frame(width: s, height: s)
                        .position(center(k, s))
                        .allowsHitTesting(false)
                }
                ForEach(model.targets, id: \.self) { t in
                    TargetMark(capture: model.piece(at: t) != nil, size: s)
                        .position(center(t, s))
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
                ForEach(model.items) { item in
                    PieceView(piece: item.piece)
                        .frame(width: s * 0.94, height: s * 0.94)
                        .position(drag?.id == item.id ? drag!.location : center(item.square, s))
                        .scaleEffect(drag?.id == item.id ? 1.12 : 1)
                        .zIndex(drag?.id == item.id ? 10 : 1)
                        // a captured piece just fades here; its farewell is the CaptureBurst below
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                ForEach(model.captures) { fx in
                    CaptureBurst(piece: fx.piece, size: s, away: direction(from: fx.fromSquare, to: fx.square, s), reduceMotion: reduceMotion,
                                 showPiece: !model.showsTrays) // with trays the piece flies into its tray instead
                        .position(center(fx.square, s))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(5)
                }
                ArrowLayer(arrows: model.arrows, square: s, center: { center($0, s) }, reduceMotion: reduceMotion)
                    .allowsHitTesting(false)
                    .zIndex(4) // above the pieces, so the number badges are visible
                if let promo = model.pendingPromotion {
                    PromotionPicker(color: promo.color, square: s) { model.choosePromotion($0) }
                        .position(promotionAnchor(promo.to, color: promo.color, s))
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.6, anchor: .top).combined(with: .opacity))
                        .zIndex(20)
                }
                accessibilityGrid(s)
                if FrameStats.enabled { FrameProbe().frame(width: 1, height: 1).allowsHitTesting(false) }
            }
            .frame(width: side, height: side)
            .contentShape(Rectangle())
            .gesture(boardGesture(s))
            .offset(x: shake)
            .animation(moveAnimation, value: model.items)
            .animation(moveAnimation, value: model.orientation)
            .animation(.easeOut(duration: 0.15), value: model.targets)
            .animation(reduceMotion ? .easeInOut(duration: 0.12) : .spring(duration: 0.3, bounce: 0.25), value: model.pendingPromotion?.to)
            .onChange(of: model.rejectCount) { _, _ in nudge() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    // MARK: Layers

    private func squares(_ s: CGFloat) -> some View {
        Canvas { ctx, size in
            for sq in Sq.all {
                let r = rect(sq, s)
                ctx.fill(Path(r), with: .color(sq.isLight ? Theme.lightSquare : Theme.darkSquare))
                if let lm = model.lastMove, sq == lm.from || sq == lm.to {
                    ctx.fill(Path(r), with: .color(Theme.gold.opacity(0.38)))
                }
                if sq == model.selected {
                    ctx.fill(Path(r), with: .color(Theme.forest.opacity(0.22)))
                }
            }
            guard model.showCoordinates && coordinatesSetting else { return }
            let font = Font.system(size: max(9, s * 0.16), weight: .semibold, design: .rounded)
            for i in 0..<8 {
                // rank numbers on the left edge, file letters on the bottom edge
                let rankSq = displaySquare(col: 0, row: i)
                ctx.draw(Text("\(rankSq.rank + 1)").font(font).foregroundStyle(rankSq.isLight ? Theme.darkSquare : Theme.lightSquare),
                         at: CGPoint(x: s * 0.1, y: CGFloat(i) * s + s * 0.14), anchor: .center)
                let fileSq = displaySquare(col: i, row: 7)
                ctx.draw(Text(String(Array("abcdefgh")[fileSq.file])).font(font).foregroundStyle(fileSq.isLight ? Theme.darkSquare : Theme.lightSquare),
                         at: CGPoint(x: CGFloat(i) * s + s * 0.9, y: 8 * s - s * 0.13), anchor: .center)
            }
        }
    }

    private func accessibilityGrid(_ s: CGFloat) -> some View {
        let lang = NotationLanguage(locale: locale)
        return ForEach(Sq.all, id: \.self) { sq in
            Color.clear
                .frame(width: s, height: s)
                .position(center(sq, s))
                .accessibilityElement()
                .accessibilityLabel(squareLabel(sq, lang))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.tap(sq) }
                .accessibilityIdentifier("square-\(sq.name)")
                .allowsHitTesting(false)
        }
    }

    private func squareLabel(_ sq: Sq, _ lang: NotationLanguage) -> String {
        guard let p = model.piece(at: sq) else { return sq.name }
        return "\(sq.name), \(PieceNames.colour(p.color, lang)) \(PieceNames.name(p.kind, lang))"
    }

    // MARK: Input

    private func boardGesture(_ s: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { g in
                if let d = drag {
                    drag = (d.id, d.from, g.location)
                    return
                }
                let moved = hypot(g.translation.width, g.translation.height) > 4
                guard moved, let start = square(at: g.startLocation, s),
                      let item = model.items.first(where: { $0.square == start }),
                      model.beginDrag(at: start) else { return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { drag = (item.id, start, g.location) }
            }
            .onEnded { g in
                if let d = drag {
                    var t = Transaction(); t.disablesAnimations = true
                    let target = square(at: g.location, s)
                    let legal = target.map { model.legalTargets(d.from).contains($0) } ?? false
                    if legal {
                        withTransaction(t) { model.drop(from: d.from, on: target); drag = nil }
                    } else {
                        // glide back home
                        withAnimation(moveAnimation) { drag = nil }
                        if target != d.from { model.drop(from: d.from, on: target) } else { model.clearSelection() }
                    }
                } else if let start = square(at: g.startLocation, s), let end = square(at: g.location, s), start != end,
                          model.beginDrag(at: start) {
                    // a quick flick arrives as start + end only: still a drag move
                    var t = Transaction(); t.disablesAnimations = true
                    withTransaction(t) { _ = model.drop(from: start, on: end) }
                } else if let sq = square(at: g.location, s) {
                    model.tap(sq)
                }
            }
    }

    private func nudge() {
        guard !reduceMotion else { return }
        withAnimation(.spring(duration: 0.08)) { shake = 5 }
        withAnimation(.spring(duration: 0.3, bounce: 0.6).delay(0.08)) { shake = 0 }
    }

    // MARK: Geometry

    /// The square shown at a display column/row (row 0 = top).
    private func displaySquare(col: Int, row: Int) -> Sq {
        model.orientation == .white ? Sq(file: col, rank: 7 - row) : Sq(file: 7 - col, rank: row)
    }

    private func rect(_ sq: Sq, _ s: CGFloat) -> CGRect {
        let col = model.orientation == .white ? sq.file : 7 - sq.file
        let row = model.orientation == .white ? 7 - sq.rank : sq.rank
        return CGRect(x: CGFloat(col) * s, y: CGFloat(row) * s, width: s, height: s)
    }

    private func center(_ sq: Sq, _ s: CGFloat) -> CGPoint {
        let r = rect(sq, s); return CGPoint(x: r.midX, y: r.midY)
    }

    private func square(at p: CGPoint, _ s: CGFloat) -> Sq? {
        let col = Int(floor(p.x / s)), row = Int(floor(p.y / s))
        guard (0..<8).contains(col), (0..<8).contains(row) else { return nil }
        return displaySquare(col: col, row: row)
    }

    /// Unit vector on screen from one square towards another (the direction a victim is knocked).
    private func direction(from a: Sq, to b: Sq, _ s: CGFloat) -> CGVector {
        let p = center(a, s), q = center(b, s)
        let dx = q.x - p.x, dy = q.y - p.y, len = max(hypot(dx, dy), 1)
        return CGVector(dx: dx / len, dy: dy / len)
    }

    /// The picker hangs from the promotion square towards the centre of the board.
    private func promotionAnchor(_ to: Sq, color: PieceColor, _ s: CGFloat) -> CGPoint {
        let c = center(to, s)
        let topEdge = rect(to, s).minY < s * 4
        return CGPoint(x: c.x, y: topEdge ? c.y - s / 2 + s * 2 : c.y + s / 2 - s * 2)
    }
}

// MARK: - Pieces and marks

struct PieceView: View {
    let piece: BoardPiece
    var body: some View {
        Image(nsImage: PieceImages.image(piece))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
            .id(piece) // a promotion swaps the image with a cross-fade
            .transition(.opacity)
    }
}

/// A capture: the victim tips over and is knocked away from the attacker while a gold ring spreads
/// on the square. With Reduce Motion: a quick fade only.
struct CaptureBurst: View {
    let piece: BoardPiece
    let size: CGFloat
    let away: CGVector
    let reduceMotion: Bool
    var showPiece = true
    @State private var t: CGFloat = 0

    var body: some View {
        ZStack {
            if !reduceMotion {
                Circle()
                    .stroke(Theme.gold.opacity(0.9 * (1 - t)), lineWidth: size * 0.06 * (1 - t) + 1)
                    .frame(width: size * (0.4 + 0.9 * t), height: size * (0.4 + 0.9 * t))
                ForEach(0..<6, id: \.self) { i in
                    let a = Double(i) / 6 * 2 * .pi
                    Circle().fill(Theme.gold.opacity(0.8 * (1 - t)))
                        .frame(width: size * 0.07, height: size * 0.07)
                        .offset(x: cos(a) * size * 0.55 * t, y: sin(a) * size * 0.55 * t)
                }
            }
            if showPiece {
            PieceView(piece: piece)
                .frame(width: size * 0.9, height: size * 0.9)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(away.dx >= 0 ? 35 : -35) * t))
                .scaleEffect(reduceMotion ? 1 : 1 - 0.35 * t)
                .offset(x: reduceMotion ? 0 : away.dx * size * 0.6 * t, y: reduceMotion ? 0 : away.dy * size * 0.6 * t - size * 0.15 * sin(.pi * t))
                .opacity(1 - t)
            }
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.55)) { t = 1 }
        }
    }
}

struct TargetMark: View {
    let capture: Bool
    let size: CGFloat
    var body: some View {
        if capture {
            Circle().strokeBorder(Theme.charcoal.opacity(0.28), lineWidth: size * 0.08)
                .frame(width: size * 0.92, height: size * 0.92)
        } else {
            Circle().fill(Theme.charcoal.opacity(0.25)).frame(width: size * 0.28, height: size * 0.28)
        }
    }
}

/// A soft red glow under a king in check; it pulses unless Reduce Motion is on.
struct CheckGlow: View {
    let reduceMotion: Bool
    @State private var pulse = false
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Theme.brick.opacity(0.85), Theme.brick.opacity(0)], center: .center, startRadius: 0, endRadius: 40))
            .scaleEffect(reduceMotion ? 1 : (pulse ? 1.15 : 0.85))
            .opacity(reduceMotion ? 0.8 : (pulse ? 0.95 : 0.6))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true }
            }
    }
}

struct PromotionPicker: View {
    let color: PieceColor
    let square: CGFloat
    let choose: (PieceKind?) -> Void
    var body: some View {
        VStack(spacing: 2) {
            ForEach([PieceKind.queen, .rook, .bishop, .knight], id: \.self) { kind in
                Button { choose(kind) } label: {
                    PieceView(piece: BoardPiece(kind, color))
                        .frame(width: square * 0.86, height: square * 0.86)
                        .frame(width: square, height: square * 0.95)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(kind.rawValue)
                .accessibilityIdentifier("promote-\(kind.rawValue)")
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.ivory).shadow(radius: 8, y: 3))
        .overlay(alignment: .topTrailing) {
            Button { choose(nil) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.charcoal.opacity(0.6)) }
                .buttonStyle(.plain).offset(x: 6, y: -6)
                .accessibilityIdentifier("promote-cancel")
        }
    }
}

/// Arrows draw themselves in (trim 0 → 1); with Reduce Motion they fade in.
struct ArrowLayer: View {
    let arrows: [BoardArrow]
    let square: CGFloat
    let center: (Sq) -> CGPoint
    let reduceMotion: Bool
    var body: some View {
        ZStack {
            ForEach(arrows) { a in
                ArrowShapeView(from: center(a.from), to: center(a.to), width: square * 0.16, color: color(a.style), reduceMotion: reduceMotion)
                    .transition(.opacity)
                if let n = a.number {
                    Text(verbatim: "\(n)")
                        .font(.system(size: square * 0.2, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: square * 0.34, height: square * 0.34)
                        .background(Circle().fill(a.style.color))
                        // on the shaft, a little way from the start square (not on top of the piece)
                        .position(x: center(a.from).x + (center(a.to).x - center(a.from).x) * 0.38,
                                  y: center(a.from).y + (center(a.to).y - center(a.from).y) * 0.38)
                        .accessibilityElement()
                        .accessibilityIdentifier("arrow-\(n)")
                        .accessibilityLabel(Text(verbatim: "\(n): \(a.from.name)–\(a.to.name)"))
                        .transition(.opacity)
                }
            }
        }
    }
    private func color(_ s: BoardArrow.Style) -> Color { s.color.opacity(s == .best ? 0.9 : 0.85) }
}

struct ArrowShapeView: View {
    let from: CGPoint, to: CGPoint, width: CGFloat, color: Color, reduceMotion: Bool
    @State private var progress: CGFloat = 0
    var body: some View {
        let angle = atan2(to.y - from.y, to.x - from.x)
        let head = width * 2.2
        let tip = to
        let shaftEnd = CGPoint(x: tip.x - cos(angle) * head * 0.8, y: tip.y - sin(angle) * head * 0.8)
        ZStack {
            Path { p in p.move(to: from); p.addLine(to: shaftEnd) }
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
            Path { p in
                p.move(to: tip)
                p.addLine(to: CGPoint(x: tip.x - cos(angle - 0.45) * head, y: tip.y - sin(angle - 0.45) * head))
                p.addLine(to: CGPoint(x: tip.x - cos(angle + 0.45) * head, y: tip.y - sin(angle + 0.45) * head))
                p.closeSubpath()
            }
            .fill(color)
            .opacity(progress >= 0.98 ? 1 : 0)
        }
        .onAppear {
            if reduceMotion { progress = 1 } else { withAnimation(.easeOut(duration: 0.35)) { progress = 1 } }
        }
    }
}


extension BoardArrow.Style {
    /// Arrow colours: best gold, alternatives blue and slate (the hint card's badges use the same).
    public var color: Color {
        switch self {
        case .hint: Theme.forest
        case .best: Theme.gold
        case .threat: Theme.brick
        case .alternative: Color(hex: 0x3E7CB1)
        case .alternative2: Color(hex: 0x6B7A8F)
        }
    }
}
