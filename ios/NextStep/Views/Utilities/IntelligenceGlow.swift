import SwiftUI

/// Where reading a posting stands, for the glow around the form.
enum ReadingGlow: Equatable {
    case idle
    /// The on-device model is reading the page.
    case reading
    /// The read filled the form: the glow flares once and fades.
    case filled
}

extension View {
    /// Rings the view's edges with a slowly turning glow while the on-device
    /// model reads a posting, then flares and fades when the form fills in.
    /// Put it on a sheet's root, so it follows the sheet's rounded corners.
    func intelligenceGlow(_ state: ReadingGlow) -> some View {
        modifier(IntelligenceGlowModifier(state: state))
    }
}

/// The colors the glow turns through. The first comes back at the end, so
/// the gradient has no seam.
private let glowColors: [Color] = [
    Color(red: 0.42, green: 0.55, blue: 1.00),   // blue
    Color(red: 0.70, green: 0.45, blue: 0.98),   // violet
    Color(red: 0.98, green: 0.45, blue: 0.70),   // pink
    Color(red: 1.00, green: 0.55, blue: 0.40),   // coral
    Color(red: 1.00, green: 0.78, blue: 0.40),   // amber
    Color(red: 0.42, green: 0.55, blue: 1.00),
]

private struct IntelligenceGlowModifier: ViewModifier {
    var state: ReadingGlow

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How much of the glow shows, 0 to 1.
    @State private var opacity = 0.0
    /// How wide and bright it is: 1 while reading, more during the flare.
    @State private var intensity = 1.0
    @State private var flares = 0

    func body(content: Content) -> some View {
        content
            .overlay {
                if opacity > 0 {
                    GlowRing(intensity: intensity, turns: !reduceMotion)
                        .opacity(opacity)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .sensoryFeedback(.success, trigger: flares)
            .onChange(of: state, initial: true) { _, state in update(for: state) }
    }

    private func update(for state: ReadingGlow) {
        switch state {
        case .reading:
            withAnimation(.easeOut(duration: 0.6)) {
                opacity = 1
                intensity = 1
            }
        case .filled:
            flares += 1
            // Reduce Motion: no swell, just a gentle fade.
            withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 0.3)) {
                opacity = 1
                intensity = reduceMotion ? 1 : 2.2
            } completion: {
                withAnimation(.easeIn(duration: 0.8)) {
                    opacity = 0
                    intensity = 1
                }
            }
        case .idle:
            withAnimation(.easeIn(duration: 0.4)) { opacity = 0 }
        }
    }
}

/// Three strokes of one turning gradient, from a sharp line at the edge to
/// a wide soft haze, so it reads as light rather than a border.
private struct GlowRing: View {
    var intensity: Double
    var turns: Bool

    var body: some View {
        TimelineView(.animation(paused: !turns)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            // One full turn every 4 seconds.
            let angle = Angle.degrees(turns ? (seconds * 90).truncatingRemainder(dividingBy: 360) : 0)
            let gradient = AngularGradient(colors: glowColors, center: .center, angle: angle)

            ZStack {
                ConcentricRectangle()
                    .stroke(gradient, lineWidth: 3 * intensity)
                ConcentricRectangle()
                    .stroke(gradient, lineWidth: 10 * intensity)
                    .blur(radius: 6 * intensity)
                ConcentricRectangle()
                    .stroke(gradient, lineWidth: 24 * intensity)
                    .blur(radius: 22 * intensity)
                    .opacity(0.7)
            }
        }
    }
}

/// A label whose color sweeps through the glow's colors, for "Reading…".
struct ShimmeringText: View {
    var text: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            // A band of color crosses the text every 1.6 seconds.
            let phase = reduceMotion ? 0.5
                : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            Text(text)
                .foregroundStyle(
                    LinearGradient(
                        stops: [
                            .init(color: .secondary, location: 0),
                            .init(color: glowColors[1], location: 0.4),
                            .init(color: glowColors[2], location: 0.5),
                            .init(color: glowColors[3], location: 0.6),
                            .init(color: .secondary, location: 1),
                        ],
                        startPoint: UnitPoint(x: phase * 2 - 1.2, y: 0.5),
                        endPoint: UnitPoint(x: phase * 2 + 0.2, y: 0.5)
                    )
                )
        }
    }
}

#Preview {
    @Previewable @State var state = ReadingGlow.reading
    NavigationStack {
        Form {
            Picker("Glow", selection: $state) {
                Text("Idle").tag(ReadingGlow.idle)
                Text("Reading").tag(ReadingGlow.reading)
                Text("Filled").tag(ReadingGlow.filled)
            }
            ShimmeringText(text: "Reading the posting…")
        }
        .navigationTitle("Glow")
    }
    .intelligenceGlow(state)
}
