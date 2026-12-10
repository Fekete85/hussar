import SwiftUI
import ChessCore
import BoardUI
import L10n
import Coach

/// The local game screen: board on the left, moves and notes on the right.
public struct GameScreen: View {
    @Bindable var controller: LocalGameController
    let review: (GameRecord) -> Void
    let rematch: (GameRecord, Bool) -> Void
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab: Tab = .moves
    @State private var showEndCard = false

    enum Tab: Hashable { case moves, coach, notes }

    public init(controller: LocalGameController, review: @escaping (GameRecord) -> Void = { _ in },
                rematch: @escaping (GameRecord, Bool) -> Void = { _, _ in }) {
        self.controller = controller; self.review = review; self.rematch = rematch
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 20) {
            BoardWithTrays(model: controller.board)
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            VStack(alignment: .leading, spacing: 12) {
                header
                if controller.hasOpponent { opponentRow }
                if controller.record.clock != nil { ClockRow(controller: controller) }
                if controller.hintsAllowed, let h = controller.hint {
                    HintCard(hint: h, plan: controller.plan, note: controller.notes.last?.text, player: controller.record.playerColor,
                             language: NotationLanguage(locale))
                } else if controller.hintsAllowed, controller.showPlanCard {
                    PlanCard(plan: controller.plan, note: controller.notes.last?.text) { controller.closePlanCard() }
                }
                Picker("", selection: $tab) {
                    Text("Moves", bundle: .l10n).tag(Tab.moves)
                    if controller.coachAllowed { Text("Coach", bundle: .l10n).tag(Tab.coach) }
                    Text("Notes", bundle: .l10n).tag(Tab.notes)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("panel-tabs")
                switch tab {
                case .moves: MoveList(game: controller.game, language: NotationLanguage(locale))
                case .coach: CoachPanel(controller: controller)
                case .notes: NotesPanel(controller: controller)
                }
                MoveEntry(controller: controller)
                controls
            }
            .frame(width: 280)
        }
        .padding(24)
        .overlay(alignment: .top) {
            if let text = controller.recap {
                RecapCard(text: text, note: controller.notes.last?.text) { withAnimation { controller.dismissRecap() } }
                    .padding(.top, 30)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.4), value: controller.recap)
        .overlay {
            if showEndCard, let outcome = controller.outcome {
                GameEndCard(outcome: outcome, playerColor: controller.hasOpponent ? controller.record.playerColor : nil,
                            review: { showEndCard = false; review(controller.record) },
                            newGame: controller.hasOpponent ? { showEndCard = false; rematch(controller.record, false) } : nil,
                            swapColours: controller.hasOpponent ? { showEndCard = false; rematch(controller.record, true) } : nil) {
                    withAnimation { showEndCard = false }
                }
                .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .onAppear { controller.language = NotationLanguage(locale) }
        .onChange(of: locale) { _, new in controller.language = NotationLanguage(new) }
        .onChange(of: controller.outcome) { _, new in
            if new != nil { Sounds.play(.gameend) }
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.3).delay(0.35)) {
                showEndCard = new != nil
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title, bundle: .l10n).font(.title3.weight(.semibold))
                statusText.font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("game-status")
            }
            Spacer()
        }
    }

    private var title: LocalizedStringKey {
        switch controller.record.mode {
        case .analysis: "Free play"
        case .learn: "Learn"
        case .practice: "Practice"
        case .lichess: "Lichess"
        }
    }

    private var statusText: Text {
        if let o = controller.outcome { return Text(GameEndCard.headline(o, playerColor: nil), bundle: .l10n) }
        return controller.game.sideToMove == .white ? Text("White to move", bundle: .l10n) : Text("Black to move", bundle: .l10n)
    }

    private var opponentRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "person.crop.circle.fill").foregroundStyle(Theme.forest)
            Text(verbatim: "Maia \(controller.record.opponentRating ?? 0)").font(.headline)
            if controller.opponentThinking {
                ProgressView().controlSize(.small)
                Text("thinking…", bundle: .l10n).foregroundStyle(.secondary).font(.callout)
                    .accessibilityIdentifier("opponent-thinking")
            }
            Spacer()
        }
        .animation(.easeInOut(duration: 0.2), value: controller.opponentThinking)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if controller.hintsAllowed { helpButtons }
            HStack(spacing: 8) { gameButtons }
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
    }

    @ViewBuilder private var helpButtons: some View {
        HStack(spacing: 8) {
            if controller.hintsAllowed {
                Button { controller.requestHint() } label: {
                    Label { Text("Hint", bundle: .l10n) } icon: { Image(systemName: "lightbulb") }
                }
                .labelStyle(.titleAndIcon)
                .disabled(!controller.isOwnersTurn || controller.opponentThinking || (controller.hint?.tier ?? 0) >= 3)
                .keyboardShortcut("h", modifiers: .command)
                .accessibilityIdentifier("hint")
                Button { controller.requestPlan() } label: {
                    Label { Text("Plan", bundle: .l10n) } icon: { Image(systemName: "map") }
                }
                .labelStyle(.titleAndIcon)
                .disabled(!controller.isOwnersTurn || controller.opponentThinking || controller.showPlanCard || (controller.hint?.tier ?? 0) >= 3)
                .accessibilityIdentifier("plan")
            }
        }
    }

    @ViewBuilder private var gameButtons: some View {
            Button { controller.takeBack() } label: { Label { Text("Take back", bundle: .l10n) } icon: { Image(systemName: "arrow.uturn.backward") } }
                .disabled(!controller.canTakeBack)
                .keyboardShortcut("z", modifiers: .command)
                .accessibilityIdentifier("takeback")
            Button { controller.flipBoard() } label: { Label { Text("Flip board", bundle: .l10n) } icon: { Image(systemName: "arrow.up.arrow.down") } }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .accessibilityIdentifier("flip")
            Spacer()
            if controller.hasOpponent && !controller.isOver {
                Button(role: .destructive) { controller.resign() } label: { Label { Text("Resign", bundle: .l10n) } icon: { Image(systemName: "flag") } }
                    .accessibilityIdentifier("resign")
            }
    }
}

/// Moves in pairs, localized SAN (EN: K Q R B N, HU: K V B F H).
struct MoveList: View {
    let game: GameState
    let language: NotationLanguage

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(rows, id: \.number) { row in
                        HStack(spacing: 0) {
                            Text("\(row.number).").monospacedDigit().foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                            cell(row.white, index: row.whiteIndex)
                            cell(row.black, index: row.blackIndex)
                        }
                        .font(.system(.body, design: .rounded))
                        .id(row.number)
                    }
                }
                .padding(.vertical, 6)
            }
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).fill(.background.secondary))
            .onChange(of: game.moves.count) { _, _ in
                // after the piece animation has started, not in the same frame
                guard let last = rows.last else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo(last.number, anchor: .bottom) }
            }
            .accessibilityIdentifier("move-list")
        }
    }

    private func cell(_ san: String?, index: Int?) -> some View {
        Text(san.map { SANLocalizer.display($0, in: language) } ?? "")
            .fontWeight(index == game.moves.count - 1 ? .semibold : .regular)
            .frame(width: 92, alignment: .leading)
            .padding(.leading, 10)
    }

    private struct Row { let number: Int; let white: String?; let black: String?; let whiteIndex: Int?; let blackIndex: Int? }

    private var rows: [Row] {
        let parts = game.startFEN.split(separator: " ")
        let startNumber = Int(parts.count > 5 ? parts[5] : "1") ?? 1
        let blackFirst = parts.count > 1 && parts[1] == "b"
        var result: [Row] = []
        var i = 0, number = startNumber
        let sans = game.sanMoves
        if blackFirst, !sans.isEmpty {
            result.append(Row(number: number, white: "…", black: sans[0], whiteIndex: nil, blackIndex: 0)); i = 1; number += 1
        }
        while i < sans.count {
            let w = sans[i], b = i + 1 < sans.count ? sans[i + 1] : nil
            result.append(Row(number: number, white: w, black: b, whiteIndex: i, blackIndex: b == nil ? nil : i + 1))
            i += 2; number += 1
        }
        return result
    }
}

struct NotesPanel: View {
    let controller: LocalGameController
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if controller.notes.isEmpty {
                        Text("Write your plan here. It stays with this game.", bundle: .l10n)
                            .foregroundStyle(.secondary).padding(8)
                    }
                    ForEach(controller.notes) { n in
                        Text(n.text).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.gold.opacity(0.15)))
                    }
                }
            }
            .frame(maxHeight: .infinity)
            HStack {
                TextField(text: $draft, prompt: Text("My plan: …", bundle: .l10n)) { EmptyView() }
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                    .accessibilityIdentifier("note-field")
                Button(action: add) { Image(systemName: "plus.circle.fill") }
                    .buttonStyle(.borderless)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("note-add")
            }
        }
    }

    private func add() { controller.addNote(draft); draft = "" }
}

/// A friendly card when the game ends.
struct GameEndCard: View {
    let outcome: GameOutcome
    let playerColor: PieceColor?
    var review: (() -> Void)?
    var newGame: (() -> Void)?
    var swapColours: (() -> Void)?
    let dismiss: () -> Void

    static func headline(_ o: GameOutcome, playerColor: PieceColor?) -> LocalizedStringKey {
        if let w = o.winner, let me = playerColor { return w == me ? "You won!" : "Good game – you lost this one." }
        switch o {
        case .checkmate(let w): return w == .white ? "Checkmate – White wins" : "Checkmate – Black wins"
        case .resigned(let w): return w == .white ? "Black resigned – White wins" : "White resigned – Black wins"
        case .timeout(let w): return w == .white ? "Time out – White wins" : "Time out – Black wins"
        case .stalemate: return "Draw by stalemate"
        case .insufficientMaterial: return "Draw – not enough material to mate"
        case .fiftyMoves: return "Draw by the fifty-move rule"
        case .threefold: return "Draw by repetition"
        case .drawAgreed: return "Draw agreed"
        case .aborted: return "Game aborted"
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: outcome.winner == nil ? "hands.clap.fill" : "crown.fill")
                .font(.system(size: 40)).foregroundStyle(Theme.gold)
            Text(Self.headline(outcome, playerColor: playerColor), bundle: .l10n)
                .font(.title2.weight(.semibold)).multilineTextAlignment(.center)
            Text("Every game teaches something. Review it when you are ready.", bundle: .l10n)
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let newGame {
                HStack {
                    Button(action: newGame) { Text("New game", bundle: .l10n).frame(minWidth: 100) }
                        .buttonStyle(.borderedProminent).tint(Theme.forest)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("endcard-new")
                    if let swapColours {
                        Button(action: swapColours) { Text("Swap colours", bundle: .l10n).frame(minWidth: 100) }
                            .accessibilityIdentifier("endcard-swap")
                    }
                }
            }
            HStack {
                if let review {
                    Button(action: review) { Text("Review the game", bundle: .l10n).frame(minWidth: 120) }
                        .modifier(ProminentIf(newGame == nil))
                        .accessibilityIdentifier("endcard-review")
                }
                Button(action: dismiss) { Text("Close", bundle: .l10n).frame(minWidth: 80) }
                    .accessibilityIdentifier("endcard-close")
            }
        }
        .padding(28)
        .frame(maxWidth: 360)
        .background(RoundedRectangle(cornerRadius: 18).fill(.regularMaterial).shadow(radius: 20, y: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("game-end-card")
    }
}

/// The review button is the default action only when there is no "New game".
struct ProminentIf: ViewModifier {
    let on: Bool
    init(_ on: Bool) { self.on = on }
    func body(content: Content) -> some View {
        if on { content.buttonStyle(.borderedProminent).tint(Theme.forest).keyboardShortcut(.defaultAction) } else { content }
    }
}

extension NotationLanguage {
    init(_ locale: Locale) { self = L10n.code(for: locale) == "hu" ? .hungarian : .english }
}

/// The three hint tiers. Tier 3: the best move and up to two good alternatives, each with what it
/// does, and the likely plan. Each candidate's UCI is its accessibility value (`candidate-N`, UI tests).
struct HintCard: View {
    let hint: Hint
    let plan: LocalGameController.PlanInfo?
    let note: String?
    let player: PieceColor
    let language: NotationLanguage
    @Environment(\.locale) private var locale

    static let styles: [BoardArrow.Style] = [.best, .alternative, .alternative2]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb.fill").foregroundStyle(Theme.gold)
            VStack(alignment: .leading, spacing: 6) {
                Text(tier1, bundle: .l10n)
                if hint.tier >= 2 {
                    Text(verbatim: L10n.format("Look at your %@ on %@.", locale: locale, PieceNames.name(hint.piece, language), hint.from.name))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if hint.tier >= 3 {
                    if hint.candidates.isEmpty {
                        Text(verbatim: L10n.format("Play %@.", locale: locale, SANLocalizer.display(hint.san, in: language))).fontWeight(.semibold)
                            .accessibilityIdentifier("candidate-1").accessibilityValue(hint.uci)
                    }
                    ForEach(Array(hint.candidates.enumerated()), id: \.offset) { i, c in candidateRow(i, c) }
                    if hint.candidates.count == 1 {
                        Text("Only one good move here.", bundle: .l10n).font(.callout).foregroundStyle(.secondary)
                            .accessibilityIdentifier("only-one-move")
                    }
                    if let plan { PlanSection(plan: plan, note: note) }
                }
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.gold.opacity(0.14)))
        .animation(.spring(duration: 0.3), value: hint.tier)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hint-card")
    }

    private func candidateRow(_ i: Int, _ c: Candidate) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(verbatim: "\(i + 1)").font(.caption.weight(.bold)).foregroundStyle(.white)
                .frame(width: 20, height: 20).background(Circle().fill(Self.styles[min(i, 2)].color))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(verbatim: SANLocalizer.display(c.move.san, in: language)).fontWeight(.semibold)
                        .accessibilityIdentifier("candidate-\(i + 1)")
                        .accessibilityValue(c.move.uci)
                    Text(rankWord(c.rank), bundle: .l10n).font(.caption)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                        .accessibilityIdentifier("candidate-rank-\(i + 1)")
                }
                Text(verbatim: PurposeTemplates.candidateLine(c, player: player, language))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("candidate-why-\(i + 1)")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func rankWord(_ r: Candidate.Rank) -> LocalizedStringKey {
        switch r { case .best: "best"; case .alsoGood: "also good"; case .playable: "playable but slower" }
    }

    private var tier1: LocalizedStringKey {
        switch hint.kind {
        case .mate: "There is a checkmate in a few moves!"
        case .winMaterial: "You can win material here."
        case .check: "A check would be strong here."
        case .defend: "Careful: you need to defend something."
        case .goodMove: "There is one move that improves your position."
        }
    }
}

/// The likely plan (template first, then the grounded LLM wording) and the owner's own plan.
struct PlanSection: View {
    let plan: LocalGameController.PlanInfo
    let note: String?
    @Environment(\.locale) private var locale
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack(spacing: 6) {
                Text("Plan", bundle: .l10n).font(.subheadline.weight(.semibold))
                if plan.refining { ProgressView().controlSize(.mini) }
            }
            if !plan.text.isEmpty {
                Text(verbatim: plan.text).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("plan-text")
                    .animation(.easeInOut(duration: 0.2), value: plan.text)
            }
            if let note {
                Text(verbatim: L10n.format("Your plan: “%@”", locale: locale, note)).italic().foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The Plan button's card: the plan alone, to compare with the owner's note.
struct PlanCard: View {
    let plan: LocalGameController.PlanInfo?
    let note: String?
    let close: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "map.fill").foregroundStyle(Theme.forest)
            VStack(alignment: .leading, spacing: 4) {
                if let plan { PlanSection(plan: plan, note: note) } else { ProgressView().controlSize(.small) }
            }
            Spacer(minLength: 0)
            Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.borderless).accessibilityIdentifier("plan-close")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.forest.opacity(0.10)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan-card")
    }
}

/// White and black clocks for Practice games; paused clocks offer "Continue".
struct ClockRow: View {
    let controller: LocalGameController

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            HStack(spacing: 10) {
                clock(.white, at: context.date)
                clock(.black, at: context.date)
                if controller.clockPaused && !controller.isOver {
                    Button { controller.resumeClock() } label: { Label { Text("Continue", bundle: .l10n) } icon: { Image(systemName: "play.fill") } }
                        .accessibilityIdentifier("clock-continue")
                }
            }
        }
    }

    private func clock(_ side: PieceColor, at date: Date) -> some View {
        let c = controller.record.clock!
        let running = c.running == side
        return HStack(spacing: 6) {
            Circle().fill(side == .white ? Theme.ivory : Theme.charcoal).frame(width: 10, height: 10)
                .overlay(Circle().stroke(.secondary, lineWidth: 0.5))
            Text(c.remaining(side, at: date).clockText).font(.system(.title3, design: .rounded).monospacedDigit().weight(running ? .semibold : .regular))
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8).fill(running ? Theme.gold.opacity(0.25) : Color.secondary.opacity(0.1)))
    }
}

/// The coach conversation: "Why?" about the last move, and free questions (grounded, ADR-0003).
/// Keyboard move entry: type a move in SAN (English or Hungarian piece letters) and press Return.
struct MoveEntry: View {
    let controller: LocalGameController
    @Environment(\.locale) private var locale
    @State private var text = ""
    @State private var rejected = false

    var body: some View {
        TextField(text: $text, prompt: Text("Type a move (e.g. Nf3)", bundle: .l10n)) { EmptyView() }
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                let lang = NotationLanguage(locale)
                let san = SANLocalizer.standardize(text.trimmingCharacters(in: .whitespaces), from: lang)
                if controller.play(san: san) || controller.play(san: text.trimmingCharacters(in: .whitespaces)) { text = ""; rejected = false } else { rejected = true }
            }
            .overlay(alignment: .trailing) {
                if rejected { Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.brick).padding(.trailing, 6) }
            }
            .disabled(controller.isOver || !controller.isOwnersTurn)
            .accessibilityIdentifier("move-entry")
            .accessibilityLabel(Text("Type a move", bundle: .l10n))
    }
}

struct CoachPanel: View {
    let controller: LocalGameController
    @Environment(\.locale) private var locale
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if controller.coachMessages.isEmpty {
                            HStack(alignment: .top, spacing: 10) {
                                Art.image("coach").resizable().scaledToFit().frame(width: 56, height: 56)
                                    .accessibilityHidden(true)
                                Text("Ask why a move was played, or ask about the position.", bundle: .l10n)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                        }
                        ForEach(controller.coachMessages) { m in
                            HStack {
                                if m.role == .owner { Spacer(minLength: 30) }
                                Text(m.text)
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(m.role == .owner ? Theme.forest.opacity(0.2) : Theme.gold.opacity(0.15)))
                                    .accessibilityIdentifier(m.role == .owner ? "coach-question" : "coach-answer")
                                if m.role == .coach { Spacer(minLength: 30) }
                            }
                            .id(m.id)
                        }
                        if controller.coachBusy { ProgressView().controlSize(.small).padding(.leading, 8) }
                    }
                }
                .onChange(of: controller.coachMessages.count) { _, _ in
                    if let last = controller.coachMessages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            .frame(maxHeight: .infinity)
            HStack {
                Button { controller.askWhyMine(language: NotationLanguage(locale)) } label: { Text("Why my move?", bundle: .l10n) }
                    .disabled(controller.coachBusy || controller.lastOwnPly == nil)
                    .accessibilityIdentifier("coach-why-mine")
                Button { controller.askWhyTheirs(language: NotationLanguage(locale)) } label: { Text("Why that move?", bundle: .l10n) }
                    .disabled(controller.coachBusy || controller.lastTheirPly == nil)
                    .accessibilityIdentifier("coach-why-theirs")
            }
            TextField(text: $draft, prompt: Text("Ask the coach…", bundle: .l10n)) { EmptyView() }
                .textFieldStyle(.roundedBorder)
                .onSubmit(send)
                .accessibilityIdentifier("coach-field")
        }
    }

    private func send() { controller.ask(draft, language: NotationLanguage(locale)); draft = "" }
}

/// "Where was I?" after a break: the recap and the owner's own plan, verbatim.
struct RecapCard: View {
    @Environment(\.locale) private var locale
    let text: String
    let note: String?
    let dismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Art.image("coach").resizable().scaledToFit().frame(width: 40, height: 40).accessibilityHidden(true)
                Text("Where was I?", bundle: .l10n).font(.headline)
                Spacer()
                Button(action: dismiss) { Image(systemName: "xmark") }.buttonStyle(.borderless).accessibilityIdentifier("recap-close")
            }
            Text(text).fixedSize(horizontal: false, vertical: true)
            if let note {
                Text(verbatim: L10n.format("Your plan: “%@”", locale: locale, note)).italic().foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: 460)
        .background(RoundedRectangle(cornerRadius: 14).fill(.regularMaterial).shadow(radius: 12, y: 4))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recap-card")
    }
}
