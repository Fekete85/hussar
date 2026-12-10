import SwiftUI
import ChessCore
import BoardUI
import L10n

/// What the owner picked in the New game sheet.
public struct NewGameChoice: Sendable {
    public enum Side: String, Sendable, CaseIterable { case white, black, random }
    public enum ClockChoice: String, Sendable, CaseIterable { case none, rapid, classical, custom }
    public var mode: GameMode = .learn
    public var side: Side = .white
    public var adaptive = true
    public var rating = 1100
    public var clock: ClockChoice = .none
    public var customMinutes = 20
    public var customIncrement = 10

    public init() {}

    public func record() -> GameRecord {
        let color: PieceColor = side == .random ? (Bool.random() ? .white : .black) : (side == .white ? .white : .black)
        let opponent = mode == .analysis ? nil : (adaptive ? PlayerRating.adaptiveOpponent : rating)
        var chess: ChessClock?
        if mode == .practice {
            switch clock {
            case .none: chess = nil
            case .rapid: chess = ChessClock(initial: .seconds(15 * 60), increment: .seconds(10))
            case .classical: chess = ChessClock(initial: .seconds(30 * 60), increment: .seconds(20))
            case .custom: chess = ChessClock(initial: .seconds(customMinutes * 60), increment: .seconds(customIncrement))
            }
        }
        var r = GameRecord(mode: mode, playerColor: mode == .analysis ? .white : color,
                           opponentName: mode == .analysis ? "" : "Maia", opponentRating: opponent, clock: chess)
        r.adaptiveOpponent = mode == .analysis ? nil : adaptive
        return r
    }
}

public struct NewGameSheet: View {
    @State private var choice = NewGameChoice()
    let start: (NewGameChoice) -> Void
    let cancel: () -> Void

    public init(start: @escaping (NewGameChoice) -> Void, cancel: @escaping () -> Void) {
        self.start = start; self.cancel = cancel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("New game", bundle: .l10n).font(.title2.weight(.semibold))
            Picker(selection: $choice.mode) {
                Text("Learn", bundle: .l10n).tag(GameMode.learn)
                Text("Practice", bundle: .l10n).tag(GameMode.practice)
                Text("Free play", bundle: .l10n).tag(GameMode.analysis)
            } label: { EmptyView() }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("newgame-mode")
            Text(modeExplanation, bundle: .l10n).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if choice.mode != .analysis {
                Form {
                    Picker(selection: $choice.side) {
                        Text("White", bundle: .l10n).tag(NewGameChoice.Side.white)
                        Text("Black", bundle: .l10n).tag(NewGameChoice.Side.black)
                        Text("Random", bundle: .l10n).tag(NewGameChoice.Side.random)
                    } label: { Text("You play", bundle: .l10n) }
                    .accessibilityIdentifier("newgame-side")
                    Toggle(isOn: $choice.adaptive) {
                        Text("Adaptive opponent (Maia ≈ \(PlayerRating.adaptiveOpponent))", bundle: .l10n)
                    }
                    .accessibilityIdentifier("newgame-adaptive")
                    if !choice.adaptive {
                        LabeledContent {
                            HStack {
                                Slider(value: Binding(get: { Double(choice.rating) }, set: { choice.rating = Int($0 / 50) * 50 }),
                                       in: 600...2600)
                                    .accessibilityIdentifier("newgame-rating")
                                Text("\(choice.rating)").monospacedDigit().frame(width: 44)
                            }
                        } label: { Text("Maia's rating", bundle: .l10n) }
                    }
                    if choice.mode == .practice {
                        Picker(selection: $choice.clock) {
                            Text("No clock", bundle: .l10n).tag(NewGameChoice.ClockChoice.none)
                            Text("Rapid 15 + 10", bundle: .l10n).tag(NewGameChoice.ClockChoice.rapid)
                            Text("Classical 30 + 20", bundle: .l10n).tag(NewGameChoice.ClockChoice.classical)
                            Text("Custom", bundle: .l10n).tag(NewGameChoice.ClockChoice.custom)
                        } label: { Text("Clock", bundle: .l10n) }
                        if choice.clock == .custom {
                            Stepper(value: $choice.customMinutes, in: 1...180) { Text("\(choice.customMinutes) minutes", bundle: .l10n) }
                            Stepper(value: $choice.customIncrement, in: 0...180) { Text("+\(choice.customIncrement) seconds per move", bundle: .l10n) }
                        }
                    }
                }
                .formStyle(.grouped)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(action: cancel) { Text("Cancel", bundle: .l10n) }.keyboardShortcut(.cancelAction)
                Button { start(choice) } label: { Text("Start", bundle: .l10n).frame(minWidth: 80) }
                    .buttonStyle(.borderedProminent).tint(Theme.forest)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("newgame-start")
            }
        }
        .padding(24)
        .frame(width: 480, height: 520) // fixed: the buttons never move when the form changes
        .animation(.easeInOut(duration: 0.2), value: choice.mode)
        .animation(.easeInOut(duration: 0.2), value: choice.adaptive)
    }

    private var modeExplanation: LocalizedStringKey {
        switch choice.mode {
        case .learn: "No clock. Ask for hints, take moves back and talk to the coach."
        case .practice: "A real game: no help until it ends, then a full review. A clock if you want one."
        default: "Move both sides yourself, for trying ideas."
        }
    }
}
