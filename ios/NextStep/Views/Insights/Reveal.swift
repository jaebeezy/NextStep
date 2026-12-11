import SwiftUI

// Insight charts start empty and animate in the first time their card
// scrolls mostly into view. A card holds the flag and hands it down through
// the environment, so each chart picks its own animation.

extension EnvironmentValues {
    /// Whether the enclosing insight card has been on screen yet. True outside
    /// a card, so charts used elsewhere, and previews, draw in full.
    @Entry var isRevealed = true
}

extension View {
    /// Animates this chart's reveal with `animation`, or not at all with Reduce Motion on.
    func revealAnimation(_ animation: Animation) -> some View {
        modifier(RevealAnimation(animation: animation))
    }
}

private struct RevealAnimation: ViewModifier {
    let animation: Animation
    @Environment(\.isRevealed) private var isRevealed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: isRevealed)
    }
}

/// Reads the reveal flag for content built in a parent's body, where
/// `@Environment` would read the parent's environment instead of the card's.
struct RevealReader<Content: View>: View {
    @Environment(\.isRevealed) private var isRevealed
    @ViewBuilder let content: (Bool) -> Content

    var body: some View { content(isRevealed) }
}

/// A titled card on the Insights screen that reveals its chart once it's
/// mostly on screen. It stays revealed after that, so scrolling back up
/// doesn't replay it; new data still animates in place.
struct InsightCard<Content: View>: View {
    let title: String
    let footnote: String?
    @ViewBuilder let content: Content
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            if let footnote {
                Text(footnote).font(.caption).foregroundStyle(.secondary)
            }
            content.environment(\.isRevealed, revealed)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        .onScrollVisibilityChange(threshold: 0.6) { visible in
            if visible { revealed = true }
        }
    }
}
