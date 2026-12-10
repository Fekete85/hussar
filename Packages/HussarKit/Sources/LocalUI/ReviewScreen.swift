import SwiftUI
import ChessCore
import BoardUI
import Coach
import L10n

public struct ReviewScreen: View {
    @Bindable var controller: ReviewController
    let close: () -> Void
    @Environment(\.locale) private var locale

    public init(controller: ReviewController, close: @escaping () -> Void) { self.controller = controller; self.close = close }

    public var body: some View {
        HStack(alignment: .top, spacing: 20) {
            BoardView(model: controller.board)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.forest))
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Review", bundle: .l10n).font(.title3.weight(.semibold))
                    Spacer()
                    Button(action: close) { Text("Close", bundle: .l10n) }.accessibilityIdentifier("review-close")
                }
                content
            }
            .frame(width: 320)
        }
        .padding(24)
        .onAppear { controller.start(language: NotationLanguage(locale)) }
        .accessibilityIdentifier("review-screen")
    }

    @ViewBuilder private var content: some View {
        if controller.running {
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: controller.progress)
                Text("Stockfish is looking at every move…", bundle: .l10n).foregroundStyle(.secondary)
            }
        } else if controller.failed {
            Text("The analysis engine is not available.", bundle: .l10n).foregroundStyle(.secondary)
        } else if controller.items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "sparkles").font(.title).foregroundStyle(Theme.gold)
                Text("No real mistakes in this game. Well played!", bundle: .l10n)
            }
            .accessibilityIdentifier("review-clean")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(controller.topItems) { item in card(item) }
                    if !controller.moreItems.isEmpty {
                        if controller.showAll {
                            ForEach(controller.moreItems) { item in card(item) }
                        } else {
                            Button { withAnimation { controller.showAll = true } } label: {
                                Text("Show \(controller.moreItems.count) more", bundle: .l10n)
                            }
                            .accessibilityIdentifier("review-more")
                        }
                    }
                }
            }
        }
    }

    private func card(_ item: ReviewItem) -> some View {
        let lang = NotationLanguage(locale)
        let selected = controller.selected == item.ply
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: "\(item.ply / 2 + 1)\(item.ply % 2 == 0 ? "." : "…") \(SANLocalizer.display(item.facts.played.san, in: lang))")
                    .font(.headline)
                SeverityBadge(severity: item.facts.severity)
                Spacer()
            }
            if let e = controller.explanations[item.ply] {
                Text(e.text).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("review-explanation")
            } else {
                ProgressView().controlSize(.small)
                    .onAppear { controller.explanationNeeded(item) }
            }
            HStack {
                Button { controller.select(item.ply) } label: { Text("Show on board", bundle: .l10n) }
                if controller.hasCard(item) {
                    Label { Text("In your training queue", bundle: .l10n) } icon: { Image(systemName: "checkmark") }
                        .foregroundStyle(.secondary).font(.callout)
                } else {
                    Button { controller.retry(item) } label: { Text("Retry this mistake", bundle: .l10n) }
                        .accessibilityIdentifier("review-retry")
                }
            }
            .controlSize(.small)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.gold.opacity(0.16) : Color.secondary.opacity(0.08)))
        .contentShape(Rectangle())
        .onTapGesture { controller.select(item.ply) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-item")
    }
}

struct SeverityBadge: View {
    let severity: Severity
    var body: some View {
        Text(label, bundle: .l10n)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.2)))
            .foregroundStyle(color)
    }
    private var label: LocalizedStringKey {
        switch severity { case .blunder: "Blunder"; case .mistake: "Mistake"; case .inaccuracy: "Inaccuracy" }
    }
    private var color: Color {
        switch severity { case .blunder: Theme.brick; case .mistake: .orange; case .inaccuracy: Theme.gold }
    }
}
