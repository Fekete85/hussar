import SwiftUI
import ChessCore
import BoardUI
import LocalUI
import OnlineUI
import L10n

public struct RootView: View {
    @Bindable var app: AppModel
    @AppStorage(L10n.overrideKey) private var language = "system"

    public init(app: AppModel) { self.app = app }

    @Environment(\.locale) private var systemLocale

    public var body: some View {
        content
            .modifier(LocaleOverride(setting: language))
            .overlay(alignment: .bottomTrailing) {
                if FrameStats.enabled {
                    // performance test hook: frame statistics since the last reset
                    TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                        Text(verbatim: " ").accessibilityIdentifier("hook-frames").accessibilityValue(FrameStats.shared.summary)
                    }
                    Button { FrameStats.shared.reset() } label: { Text(verbatim: " ") }
                        .buttonStyle(.plain).accessibilityIdentifier("hook-frames-reset")
                }
            }
            .onAppear { app.coachLanguage = coachLanguage }
            .onChange(of: language) { _, _ in app.coachLanguage = coachLanguage }
    }

    private var coachLanguage: NotationLanguage {
        L10n.code(for: L10n.overrideLocale(language) ?? systemLocale) == "hu" ? .hungarian : .english
    }

    private var content: some View {
        NavigationSplitView {
            List(selection: $app.section) {
                Label { Text("Play", bundle: .l10n) } icon: { Image(systemName: "checkerboard.rectangle") }
                    .tag(AppModel.Section.play)
                    .accessibilityIdentifier("sidebar-play")
                Label { Text("Puzzles", bundle: .l10n) } icon: { Image(systemName: "puzzlepiece.extension") }
                    .tag(AppModel.Section.puzzles)
                    .accessibilityIdentifier("sidebar-puzzles")
                Label { Text("Endgames", bundle: .l10n) } icon: { Image(systemName: "flag.checkered") }
                    .tag(AppModel.Section.endgames)
                    .accessibilityIdentifier("sidebar-endgames")
                Label { Text("Lichess", bundle: .l10n) } icon: { Image(systemName: "globe") }
                    .badge(app.online.yourMoveCount)
                    .tag(AppModel.Section.lichess)
                    .accessibilityIdentifier("sidebar-lichess")
                Label { Text("History", bundle: .l10n) } icon: { Image(systemName: "clock.arrow.circlepath") }
                    .tag(AppModel.Section.history)
                    .accessibilityIdentifier("sidebar-history")
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            switch app.section ?? .play {
            case .play:
                if let review = app.review {
                    ReviewScreen(controller: review) { app.closeReview() }.id(review.record.id)
                } else if let game = app.game {
                    GameScreen(controller: game, review: { app.showReview($0) }, rematch: { app.rematch($0, swapColours: $1) }).id(game.record.id)
                } else {
                    WelcomeView { app.showNewGame = true }
                }
            case .puzzles:
                PuzzlesScreen(controller: app.puzzles)
            case .endgames:
                EndgameScreen(controller: app.endgames)
            case .lichess:
                LichessScreen(controller: app.online)
            case .history:
                HistoryView(app: app)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { app.showNewGame = true } label: {
                    Label { Text("New game", bundle: .l10n) } icon: { Image(systemName: "plus") }
                }
                .keyboardShortcut("n", modifiers: .command)
                .accessibilityIdentifier("new-game")
            }
        }
        .frame(minWidth: 900, minHeight: 620)
        .sheet(isPresented: $app.showOnboarding) {
            OnboardingView(model: app.onboarding) { app.finishOnboarding() }
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $app.showNewGame) {
            NewGameSheet(start: { app.newGame($0) }, cancel: { app.showNewGame = false })
        }
    }
}

/// Applies the language chosen in Settings immediately (SwiftUI looks strings up by `\.locale`).
struct LocaleOverride: ViewModifier {
    let setting: String
    func body(content: Content) -> some View {
        if let locale = L10n.overrideLocale(setting) {
            content.environment(\.locale, locale)
        } else {
            content
        }
    }
}

struct WelcomeView: View {
    let start: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Art.image("welcome").resizable().scaledToFit().frame(maxWidth: 420)
                .accessibilityHidden(true)
            Text("Welcome to Hussar", bundle: .l10n).font(.largeTitle.weight(.semibold))
            Text("A calm place to learn chess. No clock unless you want one.", bundle: .l10n)
                .foregroundStyle(.secondary)
            Button(action: start) { Text("New game", bundle: .l10n).frame(minWidth: 140) }
                .buttonStyle(.borderedProminent).tint(Theme.forest).controlSize(.large)
                .accessibilityIdentifier("welcome-new-game")
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct HistoryView: View {
    let app: AppModel
    @Environment(\.locale) private var locale

    var body: some View {
        let games = app.recentGames()
        Group {
            if games.isEmpty {
                VStack(spacing: 10) {
                    Art.image("empty").resizable().scaledToFit().frame(width: 180).accessibilityHidden(true)
                    Text("No games yet", bundle: .l10n).font(.title3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(games) { rec in
                    Button { rec.outcome == nil && rec.mode != .lichess ? app.open(rec) : app.showReview(rec) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                HStack {
                                    if rec.mode == .lichess { Image(systemName: "globe").foregroundStyle(.secondary) }
                                    if !rec.opponentName.isEmpty { Text(verbatim: rec.opponentName).fontWeight(.medium) }
                                }
                                Text(rec.updatedAt.formatted(.dateTime.locale(locale)))
                                Text("\(rec.uciMoves.count) half-moves", bundle: .l10n).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(rec.outcome?.pgnResult ?? "…").monospacedDigit()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(Text("History", bundle: .l10n))
    }
}

/// The menu bar extra: "Your move: N" across the owner's Lichess games.
public struct MenuBarContent: View {
    let app: AppModel
    public init(app: AppModel) { self.app = app }
    public var body: some View {
        if app.online.games.isEmpty {
            Text("No Lichess games", bundle: .l10n)
        }
        ForEach(app.online.games) { g in
            Button {
                NSApp.activate(); app.section = .lichess; app.online.open(g.id)
            } label: {
                Text(verbatim: (g.isMyTurn ? "● " : "○ ") + g.opponent)
            }
        }
        Divider()
        Button { NSApp.activate(); app.section = .play } label: { Text("Open Hussar", bundle: .l10n) }
        Button { NSApp.terminate(nil) } label: { Text("Quit", bundle: .l10n) }
    }
}

public struct MenuBarLabel: View {
    let app: AppModel
    public init(app: AppModel) { self.app = app }
    public var body: some View {
        let n = app.online.yourMoveCount
        if n > 0 { Text("Your move: \(n)", bundle: .l10n) } else { Image(systemName: "checkerboard.rectangle") }
    }
}
