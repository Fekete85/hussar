import SwiftUI
import Observation
import ChessCore
import BoardUI
import Training
import Coach
import L10n

@MainActor
@Observable
public final class OnboardingModel {
    public enum Step: Int { case language, experience, calibration, coach, done }
    public var step: Step = .language
    public var experience: Calibration.Experience = .casual
    public let board = BoardModel()
    public private(set) var puzzles: [Puzzle] = []
    public private(set) var index = 0
    public private(set) var results: [(Int, Bool)] = []
    public private(set) var session: PuzzleSession?
    public private(set) var lastCorrect: Bool?
    public private(set) var llmReady: Bool?
    private let engines: Engines?

    public init(engines: Engines?) {
        self.engines = engines
        board.onMoveRequest = { [weak self] f, t, p in self?.move(f, t, p) }
    }

    public func startCalibration() {
        step = .calibration
        puzzles = Calibration.puzzleRatings.compactMap { r in engines?.puzzles?.puzzles(theme: "short", rating: (r - 50)...(r + 50), limit: 1).first }
        index = 0; results = []
        load()
    }

    private func load() {
        lastCorrect = nil
        guard index < puzzles.count, let s = try? PuzzleSession(puzzles[index]) else { finishCalibration(); return }
        session = s
        board.orientation = s.solver; board.show(s.game); board.movableSide = s.solver
    }

    func move(_ f: Sq, _ t: Sq, _ p: PieceKind?) {
        guard var s = session, s.result == .inProgress else { return }
        let uci = f.name + t.name + (p.map { ["queen": "q", "rook": "r", "bishop": "b", "knight": "n"][$0.rawValue]! } ?? "")
        let r = s.attempt(uci)
        session = s
        board.show(s.game)
        if !r.correct || s.result != .inProgress {
            let solved = s.result == .solved
            results.append((s.puzzle.rating, solved)); lastCorrect = solved
            board.movableSide = nil
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(900))
                guard let self else { return }
                self.index += 1; self.load()
            }
        } else {
            board.movableSide = s.solver
        }
    }

    public func skipPuzzle() {
        guard let s = session else { return }
        results.append((s.puzzle.rating, false)); index += 1; load()
    }

    private func finishCalibration() {
        PlayerRating.current = Calibration.estimate(prior: Calibration.prior(experience), results: results)
        session = nil
        step = .coach
        checkLLM()
    }

    public func checkLLM() {
        llmReady = nil
        Task { llmReady = await LMStudioTransport(settings: LLMPreferences.load()).check() }
    }
}

public struct OnboardingView: View {
    @Bindable var model: OnboardingModel
    @AppStorage(L10n.overrideKey) private var language = "system"
    let finish: () -> Void

    public init(model: OnboardingModel, finish: @escaping () -> Void) { self.model = model; self.finish = finish }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch model.step {
            case .language: languageStep
            case .experience: experienceStep
            case .calibration: calibrationStep
            case .coach, .done: coachStep
            }
        }
        .padding(28)
        .frame(width: 620, height: 560)
        .animation(.easeInOut(duration: 0.25), value: model.step)
        .accessibilityIdentifier("onboarding")
    }

    private var languageStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome to Hussar", bundle: .l10n).font(.largeTitle.weight(.semibold))
            Text("Choose your language. You can change it later in Settings.", bundle: .l10n).foregroundStyle(.secondary)
            Picker("", selection: $language) {
                Text("Follow the system", bundle: .l10n).tag("system")
                Text(verbatim: "English").tag("en")
                Text(verbatim: "Magyar").tag("hu")
            }
            .pickerStyle(.radioGroup).labelsHidden()
            Spacer()
            HStack { Spacer(); next { model.step = .experience } }
        }
    }

    private var experienceStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("How much chess have you played?", bundle: .l10n).font(.title2.weight(.semibold))
            Picker("", selection: $model.experience) {
                Text("I know the rules, but I have hardly played", bundle: .l10n).tag(Calibration.Experience.newcomer)
                Text("I play now and then", bundle: .l10n).tag(Calibration.Experience.casual)
                Text("I play regularly", bundle: .l10n).tag(Calibration.Experience.regular)
            }
            .pickerStyle(.radioGroup).labelsHidden()
            Text("Next, five short puzzles help me find your level. No pressure – skip any you like.", bundle: .l10n)
                .foregroundStyle(.secondary)
            Spacer()
            HStack { Spacer(); next { model.startCalibration() } }
        }
    }

    private var calibrationStep: some View {
        HStack(alignment: .top, spacing: 18) {
            BoardView(model: model.board)
                .padding(3).background(RoundedRectangle(cornerRadius: 5).fill(Theme.forest))
                .frame(width: 340, height: 340)
            VStack(alignment: .leading, spacing: 12) {
                Text("Puzzle \(min(model.index + 1, 5)) of 5", bundle: .l10n).font(.title3.weight(.semibold))
                    .accessibilityIdentifier("calibration-progress")
                if let s = model.session {
                    Text(s.solver == .white ? "Find the best move for White" : "Find the best move for Black", bundle: .l10n)
                }
                if let ok = model.lastCorrect {
                    Label { Text(ok ? "Correct!" : "Not quite – next one.", bundle: .l10n) }
                        icon: { Image(systemName: ok ? "checkmark.circle.fill" : "arrow.right.circle") }
                        .foregroundStyle(ok ? .green : .secondary)
                }
                Spacer()
                Button { model.skipPuzzle() } label: { Text("Skip", bundle: .l10n) }
                    .accessibilityIdentifier("calibration-skip")
            }
        }
    }

    private var coachStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your coach", bundle: .l10n).font(.title2.weight(.semibold))
            Text("Your starting level: \(PlayerRating.current). Maia will play a little above it.", bundle: .l10n)
                .accessibilityIdentifier("onboarding-level")
            Divider()
            switch model.llmReady {
            case nil: ProgressView().controlSize(.small)
            case true?: Label { Text("LM Studio is ready: the coach will write friendly explanations.", bundle: .l10n) }
                    icon: { Image(systemName: "checkmark.circle.fill") }.foregroundStyle(.green)
            case false?:
                VStack(alignment: .leading, spacing: 8) {
                    Label { Text("LM Studio is not running. The coach still works with built-in explanations.", bundle: .l10n) }
                        icon: { Image(systemName: "info.circle") }.foregroundStyle(.orange)
                    Text("For friendlier explanations: install LM Studio, download the model qwen/qwen3.8-27b, and start the server (Developer → Start Server). Hussar finds it at localhost:1234.", bundle: .l10n)
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button { model.checkLLM() } label: { Text("Check again", bundle: .l10n) }
                }
            }
            Spacer()
            HStack {
                Spacer()
                Button { finish() } label: { Text("Start playing", bundle: .l10n).frame(minWidth: 120) }
                    .buttonStyle(.borderedProminent).tint(Theme.forest).keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("onboarding-finish")
            }
        }
    }

    private func next(_ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text("Continue", bundle: .l10n).frame(minWidth: 100) }
            .buttonStyle(.borderedProminent).tint(Theme.forest).keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("onboarding-next")
    }
}
