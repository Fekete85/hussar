import SwiftUI
import ChessCore
import BoardUI
import Training
import L10n

public struct PuzzlesScreen: View {
    @Bindable var controller: PuzzleController
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(controller: PuzzleController) { self.controller = controller }

    public var body: some View {
        HStack(alignment: .top, spacing: 20) {
            BoardView(model: controller.board)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.forest))
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            VStack(alignment: .leading, spacing: 14) {
                Text("Puzzles", bundle: .l10n).font(.title3.weight(.semibold))
                Picker("", selection: $controller.source) {
                    Text("Practice", bundle: .l10n).tag(PuzzleController.Source.practice)
                    Text("Review queue (\(controller.dueCount))", bundle: .l10n).tag(PuzzleController.Source.queue)
                }
                .pickerStyle(.segmented).labelsHidden()
                .accessibilityIdentifier("puzzle-source")
                if controller.source == .practice {
                    Picker(selection: $controller.theme) {
                        Text("All themes", bundle: .l10n).tag(String?.none)
                        ForEach(controller.themes, id: \.self) { t in Text(LocalizedStringKey("theme." + t), bundle: .l10n).tag(String?.some(t)) }
                    } label: { Text("Theme", bundle: .l10n) }
                    .accessibilityIdentifier("puzzle-theme")
                    Picker(selection: $controller.levelOffset) {
                        Text("Easier", bundle: .l10n).tag(-200)
                        Text("My level", bundle: .l10n).tag(0)
                        Text("Harder", bundle: .l10n).tag(200)
                    } label: { Text("Difficulty", bundle: .l10n) }
                    .accessibilityIdentifier("puzzle-level")
                }
                status
                Spacer()
                HStack {
                    if let s = controller.session, s.puzzle.rating > 0 {
                        Text(verbatim: "\(s.puzzle.rating)").monospacedDigit().foregroundStyle(.secondary)
                            .accessibilityIdentifier("puzzle-rating")
                    }
                    Spacer()
                    Button { controller.next() } label: { Text("Next puzzle", bundle: .l10n) }
                        .keyboardShortcut(.return, modifiers: .command)
                        .accessibilityIdentifier("puzzle-next")
                }
            }
            .frame(width: 280)
        }
        .padding(24)
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: controller.feedback)
        .overlay(alignment: .bottomLeading) {
            if controller.testHooks {
                Text(verbatim: " ").accessibilityIdentifier("hook-expected").accessibilityValue(controller.hookExpected ?? "")
                Text(verbatim: " ").accessibilityIdentifier("hook-wrong").accessibilityValue(controller.hookWrong ?? "")
            }
        }
    }

    @ViewBuilder private var status: some View {
        if controller.session == nil {
            Text(controller.source == .queue ? "Nothing to review today. Well done!" : "No puzzle matches this filter.", bundle: .l10n)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("puzzle-empty")
        } else if let s = controller.session {
            VStack(alignment: .leading, spacing: 8) {
                Text(s.solver == .white ? "Find the best move for White" : "Find the best move for Black", bundle: .l10n).font(.headline)
                switch controller.feedback {
                case .none: EmptyView()
                case .correct: Label { Text("Correct – keep going!", bundle: .l10n) } icon: { Image(systemName: "checkmark.circle.fill") }.foregroundStyle(.green)
                case .solved: Label { Text("Solved!", bundle: .l10n) } icon: { Image(systemName: "star.fill") }.foregroundStyle(Theme.gold)
                        .accessibilityIdentifier("puzzle-solved")
                case .wrong, .failed:
                    VStack(alignment: .leading, spacing: 4) {
                        Label { Text("Not this time. The arrow shows the solution.", bundle: .l10n) } icon: { Image(systemName: "arrow.uturn.backward.circle") }
                            .foregroundStyle(Theme.brick)
                        Text("It will come back in your review queue.", bundle: .l10n).font(.callout).foregroundStyle(.secondary)
                    }
                    .accessibilityIdentifier("puzzle-failed")
                }
            }
            .transition(.opacity)
        }
    }
}
