import SwiftUI
import ChessCore
import BoardUI
import Online
import L10n

public struct LichessScreen: View {
    @Bindable var controller: OnlineController
    @State private var friend = ""
    @State private var challengeKind = 0

    public init(controller: OnlineController) { self.controller = controller }

    public var body: some View {
        Group {
            if let g = controller.current {
                OnlineGameScreen(game: g, close: { controller.close() },
                                 seek: { s in controller.close(); controller.seek(s) },
                                 review: controller.onReview.map { open in {
                                     // only a finished game has a record: no analysis while it runs
                                     guard let rec = g.state?.finishedRecord else { return }
                                     controller.close(); open(rec)
                                 } })
            } else {
                switch controller.status {
                case .offline: offline
                case .signedOut, .signingIn: signIn
                case .connecting: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case .online: lobby
                }
            }
        }
    }

    private var offline: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.slash").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Lichess needs the internet", bundle: .l10n).font(.title3.weight(.semibold))
            Text("Everything else in Hussar works offline: play Maia, solve puzzles, review your games.", bundle: .l10n)
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { controller.resync() } label: { Text("Try again", bundle: .l10n) }
        }
        .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("lichess-offline")
    }

    private var signIn: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.2.circle").font(.system(size: 48)).foregroundStyle(Theme.forest)
            Text("Play people on Lichess", bundle: .l10n).font(.title2.weight(.semibold))
            Text("Sign in with your Lichess account in the browser. Hussar never helps in online games: no hints, no engine, no coach until the game is over.", bundle: .l10n)
                .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
            Button { controller.signIn() } label: { Text("Sign in with Lichess", bundle: .l10n).frame(minWidth: 180) }
                .buttonStyle(.borderedProminent).tint(Theme.forest).controlSize(.large)
                .disabled(controller.status == .signingIn)
                .accessibilityIdentifier("lichess-signin")
            if controller.status == .signingIn { Text("Waiting for the browser…", bundle: .l10n).foregroundStyle(.secondary) }
        }
        .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var lobby: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your games", bundle: .l10n).font(.title3.weight(.semibold))
                if controller.games.isEmpty {
                    Text("No games yet. Start one on the right.", bundle: .l10n).foregroundStyle(.secondary)
                }
                ForEach(controller.games) { g in
                    Button { controller.open(g.id) } label: {
                        HStack {
                            Circle().fill(g.isMyTurn ? Theme.gold : Color.secondary.opacity(0.3)).frame(width: 10, height: 10)
                            Text(verbatim: g.opponent).fontWeight(.medium)
                            Text(LocalizedStringKey("speed." + g.speed), bundle: .l10n).foregroundStyle(.secondary)
                            Spacer()
                            if g.isMyTurn { Text("Your move", bundle: .l10n).foregroundStyle(Theme.gold) }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("lichess-game-\(g.id)")
                }
                if !controller.challenges.isEmpty {
                    Text("Challenges", bundle: .l10n).font(.headline).padding(.top, 8)
                    ForEach(controller.challenges, id: \.id) { c in
                        HStack {
                            Text(verbatim: c.from).fontWeight(.medium)
                            Text(LocalizedStringKey("speed." + (c.unlimited ? "unlimited" : c.speed)), bundle: .l10n).foregroundStyle(.secondary)
                            Spacer()
                            Button { controller.accept(c.id) } label: { Text("Accept", bundle: .l10n) }
                            Button { controller.decline(c.id) } label: { Text("Decline", bundle: .l10n) }
                        }
                    }
                }
                Spacer()
                HStack {
                    if let u = controller.user { Text(verbatim: u.username).foregroundStyle(.secondary) }
                    Spacer()
                    Button { controller.signOut() } label: { Text("Sign out", bundle: .l10n) }.accessibilityIdentifier("lichess-signout")
                }
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 12) {
                Text("New game", bundle: .l10n).font(.title3.weight(.semibold))
                if controller.seeking {
                    HStack { ProgressView().controlSize(.small); Text("Looking for an opponent…", bundle: .l10n) }
                    Button { controller.cancelSeek() } label: { Text("Cancel", bundle: .l10n) }
                } else {
                    seekButton("Rapid 10 + 5", .realTime(minutes: 10, increment: 5))
                    seekButton("Rapid 15 + 10", .realTime(minutes: 15, increment: 10))
                    seekButton("Classical 30 + 20", .realTime(minutes: 30, increment: 20))
                    seekButton("Correspondence: 3 days per move", .correspondence(days: 3))
                    seekButton("Correspondence: 7 days per move", .correspondence(days: 7))
                }
                Divider()
                Text("Challenge a friend", bundle: .l10n).font(.headline)
                TextField(text: $friend, prompt: Text("Lichess username", bundle: .l10n)) { EmptyView() }
                    .textFieldStyle(.roundedBorder)
                Picker("", selection: $challengeKind) {
                    Text("Rapid 15 + 10", bundle: .l10n).tag(0)
                    Text("Classical 30 + 20", bundle: .l10n).tag(1)
                    Text("Correspondence: 3 days per move", bundle: .l10n).tag(2)
                    Text("Unlimited", bundle: .l10n).tag(3)
                }.labelsHidden()
                Button {
                    switch challengeKind {
                    case 0: controller.challenge(friend, minutes: 15, increment: 10, days: nil)
                    case 1: controller.challenge(friend, minutes: 30, increment: 20, days: nil)
                    case 2: controller.challenge(friend, minutes: nil, increment: 0, days: 3)
                    default: controller.challenge(friend, minutes: nil, increment: 0, days: nil)
                    }
                } label: { Text("Send challenge", bundle: .l10n) }
                .disabled(friend.isEmpty)
                if let e = controller.lastError { Text(verbatim: e).font(.caption).foregroundStyle(Theme.brick) }
                Spacer()
            }
            .frame(width: 300)
        }
        .padding(24)
    }

    private func seekButton(_ title: LocalizedStringKey, _ s: LichessClient.Seek) -> some View {
        Button { controller.seek(s) } label: { Text(title, bundle: .l10n).frame(maxWidth: .infinity, alignment: .leading) }
            .controlSize(.large)
    }
}

/// An online game: board, moves, clocks and the owner's notes – and nothing that could help.
struct OnlineGameScreen: View {
    @Bindable var game: OnlineGameController
    let close: () -> Void
    var seek: (LichessClient.Seek) -> Void = { _ in }
    var review: (() -> Void)?
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = ""
    @State private var showEndCard = false

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            BoardWithTrays(model: game.board, shadow: false)
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(verbatim: "\(game.state?.white ?? "…") – \(game.state?.black ?? "…")").font(.title3.weight(.semibold))
                    Spacer()
                    Button(action: close) { Text("Back", bundle: .l10n) }.accessibilityIdentifier("online-back")
                }
                if let s = game.state {
                    if s.isOver {
                        Text("Game over – the review is in your history", bundle: .l10n).foregroundStyle(Theme.gold)
                    } else {
                        Text(s.isMyTurn ? "Your move" : "Waiting for your opponent", bundle: .l10n)
                            .foregroundStyle(s.isMyTurn ? Theme.gold : .secondary)
                            .accessibilityIdentifier("online-turn")
                    }
                    if let c = s.clock {
                        HStack(spacing: 12) {
                            Text(verbatim: "○ \(c.white.clockText)").monospacedDigit()
                            Text(verbatim: "● \(c.black.clockText)").monospacedDigit()
                        }
                    } else if let d = s.daysPerTurn {
                        Text("\(d) days per move", bundle: .l10n)
                    }
                }
                ScrollView {
                    Text(verbatim: moveText).font(.system(.body, design: .rounded)).frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("online-moves")
                }
                .frame(maxHeight: 160)
                if game.showNotesReminder, let last = game.notes.last {
                    // "Where was I?" in an online game: only the owner's own notes, never AI (fair play)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Where was I?", bundle: .l10n).font(.headline)
                        Text(verbatim: L10n.format("Your plan: “%@”", locale: locale, last.text)).italic()
                    }
                    .padding(10).background(RoundedRectangle(cornerRadius: 8).fill(Theme.gold.opacity(0.18)))
                    .onTapGesture { game.showNotesReminder = false }
                    .accessibilityIdentifier("online-notes-reminder")
                }
                Text("Notes", bundle: .l10n).font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(game.notes) { n in Text(n.text).padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Theme.gold.opacity(0.14))) }
                    }
                }
                .frame(maxHeight: .infinity)
                TextField(text: $draft, prompt: Text("My plan: …", bundle: .l10n)) { EmptyView() }
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { game.addNote(draft); draft = "" }
                    .accessibilityIdentifier("online-note")
                HStack {
                    Button { game.offerDraw() } label: { Text("Offer a draw", bundle: .l10n) }
                    Spacer()
                    Button(role: .destructive) { game.resign() } label: { Text("Resign", bundle: .l10n) }
                }
                .disabled(game.state?.isOver ?? true)
                if let e = game.error { Text(verbatim: e).font(.caption).foregroundStyle(Theme.brick) }
            }
            .frame(width: 280)
        }
        .padding(24)
        .overlay {
            if showEndCard, let st = game.state, st.isOver {
                OnlineEndCard(state: st, newGame: st.sameTimeControlSeek.map { s in { showEndCard = false; seek(s) } },
                              review: st.finishedRecord != nil ? review : nil,
                              lobby: close) { withAnimation { showEndCard = false } }
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .onChange(of: game.state?.isOver ?? false) { _, over in
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.3).delay(0.35)) { showEndCard = over }
        }
    }

    private var moveText: String {
        guard let g = game.game else { return "" }
        let lang: NotationLanguage = L10n.code(for: locale) == "hu" ? .hungarian : .english
        var out: [String] = []
        for (i, san) in g.sanMoves.enumerated() {
            out.append((i % 2 == 0 ? "\(i / 2 + 1). " : "") + SANLocalizer.display(san, in: lang))
        }
        return out.joined(separator: " ")
    }
}

/// The end of a Lichess game: a new seek with the same time control, or back to the lobby.
/// (Online modules show no analysis here: the review is in History.)
struct OnlineEndCard: View {
    let state: OnlineGameState
    let newGame: (() -> Void)?
    let review: (() -> Void)?
    let lobby: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: state.winner == nil ? "hands.clap.fill" : (state.winner == state.myColor ? "crown.fill" : "flag.fill"))
                .font(.system(size: 40)).foregroundStyle(Theme.gold)
            Text(headline, bundle: .l10n).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
            Text("Game over. Analysis is allowed now: review it here or later in your history.", bundle: .l10n)
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let review {
                Button(action: review) { Label { Text("Review the game", bundle: .l10n) } icon: { Image(systemName: "magnifyingglass") }.frame(minWidth: 200) }
                    .buttonStyle(.borderedProminent).tint(Theme.gold)
                    .accessibilityIdentifier("online-endcard-review")
            }
            if let newGame {
                Button(action: newGame) { Text("New game, same time control", bundle: .l10n).frame(minWidth: 200) }
                    .buttonStyle(.borderedProminent).tint(Theme.forest)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("online-endcard-new")
            }
            HStack {
                Button(action: lobby) { Text("Back to lobby", bundle: .l10n).frame(minWidth: 100) }
                    .accessibilityIdentifier("online-endcard-lobby")
                Button(action: dismiss) { Text("Close", bundle: .l10n).frame(minWidth: 80) }
                    .accessibilityIdentifier("online-endcard-close")
            }
        }
        .padding(28)
        .frame(maxWidth: 380)
        .background(RoundedRectangle(cornerRadius: 18).fill(.regularMaterial).shadow(radius: 20, y: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("online-end-card")
    }

    private var isAborted: Bool { state.status == "aborted" }

    private var headline: LocalizedStringKey {
        guard let w = state.winner else { return isAborted ? "Game aborted" : "Draw" }
        return w == state.myColor ? "You won!" : "Good game – you lost this one."
    }
}
