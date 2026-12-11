import SwiftUI

/// Draws the application funnel as a Sankey diagram from `funnel_links` rows.
/// Swift Charts has no Sankey mark, so this lays it out and draws it in a Canvas.
/// In an insight card it fills in from left to right when first revealed.
struct SankeyView: View {
    let links: [FunnelLink]
    @Environment(\.isRevealed) private var isRevealed

    var body: some View {
        SankeyCanvas(links: links, progress: isRevealed ? 1 : 0)
            .revealAnimation(.easeInOut(duration: 2.2).delay(0.15))
            .accessibilityElement()
            .accessibilityLabel("Application pipeline")
            .accessibilityValue(links.map { "\($0.source) to \($0.target): \($0.value)" }.joined(separator: ", "))
            .overlay {
                if links.isEmpty {
                    Text("No applied applications yet").foregroundStyle(.secondary)
                }
            }
    }
}

/// The diagram drawn at `progress` through its reveal, 0 to 1. Animatable,
/// so the Canvas redraws every frame of the animation.
private struct SankeyCanvas: View, Animatable {
    let links: [FunnelLink]
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// Width of the soft leading edge of the sweep.
    private static let feather: CGFloat = 70

    var body: some View {
        Canvas { context, size in
            let layout = SankeyLayout(links: links, size: size)
            let feather = Self.feather
            // The sweep's leading edge: off the left at 0, past the right edge at 1,
            // so the feathered edge has fully left the diagram when it's done.
            let sweep = CGFloat(progress) * (size.width + feather)

            // Bands show up to the sweep, fading out across the feather.
            context.drawLayer { layer in
                if progress < 1 {
                    layer.clipToLayer { mask in
                        let fadeStart = max(0, min(1, (sweep - feather) / size.width))
                        let fadeEnd = max(fadeStart, min(1, sweep / size.width))
                        let gradient = Gradient(stops: [
                            .init(color: .black, location: fadeStart),
                            .init(color: .clear, location: fadeEnd),
                        ])
                        mask.fill(Path(CGRect(origin: .zero, size: size)),
                                  with: .linearGradient(gradient, startPoint: .zero,
                                                        endPoint: CGPoint(x: size.width, y: 0)))
                    }
                }
                for band in layout.bands {
                    layer.fill(band.path, with: .color(band.color.opacity(0.3)))
                }
            }

            for node in layout.nodes {
                // Each stage grows down from its top as the sweep reaches it, eased out.
                let reached = max(0, min(1, (sweep - node.rect.minX) / (feather * 0.8)))
                guard reached > 0 else { continue }
                let grown = 1 - pow(1 - reached, 3)
                var rect = node.rect
                rect.size.height *= grown
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(node.color))

                var labelContext = context
                labelContext.opacity = grown
                drawLabel(for: node, layout: layout, in: &labelContext)
            }
        }
    }

    /// The label sits just above its node: name, then count. The layout
    /// leaves room for it there, so labels never collide.
    private func drawLabel(for node: SankeyLayout.Node, layout: SankeyLayout,
                           in context: inout GraphicsContext) {
        func label(_ font: Font) -> GraphicsContext.ResolvedText {
            context.resolve(Text("\(Text(node.displayName).fontWeight(.semibold))\n\(node.value)")
                .font(font)
                .foregroundStyle(.primary))
        }
        // Narrow screens: drop to a smaller size rather than overlap the next column.
        var resolved = label(.caption2)
        if resolved.measure(in: CGSize(width: CGFloat.infinity, height: .infinity)).width > layout.labelWidth {
            resolved = label(.system(size: 9))
        }
        let textSize = resolved.measure(in: CGSize(width: layout.labelWidth, height: SankeyLayout.labelHeight))
        let origin = CGPoint(x: node.rect.minX, y: node.rect.minY - SankeyLayout.labelGap)

        // A soft backing keeps labels readable where they sit over bands.
        let backing = CGRect(x: origin.x - 2, y: origin.y - textSize.height - 1,
                             width: textSize.width + 4, height: textSize.height + 2)
        context.fill(Path(roundedRect: backing, cornerRadius: 4),
                     with: .style(.background.opacity(0.8)))
        context.draw(resolved, at: origin, anchor: .bottomLeading)
    }
}

/// Column-based Sankey layout: each stage sits one column right of the
/// furthest stage that feeds it; node heights are proportional to flow.
nonisolated struct SankeyLayout {
    struct Node {
        let name: String
        let value: Int
        let column: Int
        var rect: CGRect = .zero
        var color: Color { SankeyLayout.color(for: name) }
        var displayName: String { SankeyLayout.shortNames[name] ?? name }
    }

    struct Band {
        let path: Path
        let color: Color
    }

    private(set) var nodes: [Node] = []
    private(set) var bands: [Band] = []
    /// Widest a label may be: the space between two columns.
    private(set) var labelWidth: CGFloat = 80
    /// Room kept above every node for its two-line label.
    static let labelHeight: CGFloat = 28
    /// Space between a label and the top of its node.
    static let labelGap: CGFloat = 2

    /// Shorter names so every label fits between two columns on a phone.
    static let shortNames = ["Awaiting reply": "Waiting", "In progress": "Active"]

    /// Reading order within a column: progress on top, exits below.
    private static let order = [
        "Applied", "Responded", "Interviewed", "Offer", "Accepted", "Deciding",
        "In progress", "Awaiting reply", "Declined", "Ghosted", "Rejected", "Withdrawn",
    ]

    static func color(for name: String) -> Color {
        switch name {
        case "Offer", "Accepted": .green
        case "Rejected": .red
        case "Declined": .orange
        case "Ghosted", "Withdrawn", "Awaiting reply": .gray
        case "Interviewed": .indigo
        case "Responded": .teal
        default: .blue
        }
    }

    init(links: [FunnelLink], size: CGSize) {
        let links = links.filter { $0.value > 0 }
        guard !links.isEmpty else { return }

        let names = Set(links.flatMap { [$0.source, $0.target] })

        // Column = longest path from a source-only node.
        var column = Dictionary(uniqueKeysWithValues: names.map { ($0, 0) })
        for _ in names {
            for link in links where column[link.target]! < column[link.source]! + 1 {
                column[link.target] = column[link.source]! + 1
            }
        }
        let lastColumn = column.values.max() ?? 0

        var inflow: [String: Int] = [:], outflow: [String: Int] = [:]
        for link in links {
            outflow[link.source, default: 0] += link.value
            inflow[link.target, default: 0] += link.value
        }

        func rank(_ name: String) -> Int { Self.order.firstIndex(of: name) ?? Self.order.count }

        var built = names
            .map { Node(name: $0, value: max(inflow[$0] ?? 0, outflow[$0] ?? 0), column: column[$0]!) }
            .sorted { (rank($0.name), $0.name) < (rank($1.name), $1.name) }

        // Geometry: each node has its label above it, so every node in a column
        // reserves label height, and the last column keeps room on the right.
        let nodeWidth: CGFloat = 10
        let labelSpace = Self.labelHeight + Self.labelGap
        let gap: CGFloat = 6 + labelSpace
        let rightInset: CGFloat = 56
        let span = size.width - rightInset - nodeWidth
        let columnStep = lastColumn > 0 ? span / CGFloat(lastColumn) : 0
        // Between columns a label may not reach the next column; the last
        // column's labels use the right inset, which is at least as wide.
        labelWidth = lastColumn > 0 ? min(columnStep - 4, rightInset + nodeWidth) : size.width

        let byColumn = Dictionary(grouping: built.indices, by: { built[$0].column })
        let scale = byColumn.values.map { indices -> CGFloat in
            let total = indices.reduce(0) { $0 + built[$1].value }
            let free = size.height - labelSpace - gap * CGFloat(indices.count - 1)
            return total > 0 ? max(free, 1) / CGFloat(total) : .infinity
        }.min() ?? 1

        for (col, indices) in byColumn {
            let heights = indices.map { max(CGFloat(built[$0].value) * scale, 2) }
            let total = heights.reduce(0, +) + gap * CGFloat(indices.count - 1)
            var y = labelSpace + (size.height - labelSpace - total) / 2
            for (i, index) in indices.enumerated() {
                let x = CGFloat(col) * columnStep
                built[index].rect = CGRect(x: x, y: y, width: nodeWidth, height: heights[i])
                y += heights[i] + gap
            }
        }
        nodes = built

        // Bands: stack outgoing links down each source and incoming down each target,
        // both in the vertical order of the node at the other end.
        let rectOf = Dictionary(uniqueKeysWithValues: built.map { ($0.name, $0.rect) })
        var sourceOffset: [String: CGFloat] = [:], targetOffset: [String: CGFloat] = [:]
        let sortedBySource = links.sorted { rectOf[$0.target]!.minY < rectOf[$1.target]!.minY }
        var sourceY: [FunnelLink: CGFloat] = [:]
        for link in sortedBySource {
            sourceY[link] = rectOf[link.source]!.minY + sourceOffset[link.source, default: 0]
            sourceOffset[link.source, default: 0] += CGFloat(link.value) * scale
        }
        let sortedByTarget = links.sorted { rectOf[$0.source]!.minY < rectOf[$1.source]!.minY }
        for link in sortedByTarget {
            let thickness = CGFloat(link.value) * scale
            let s = rectOf[link.source]!, t = rectOf[link.target]!
            let ty = t.minY + targetOffset[link.target, default: 0]
            targetOffset[link.target, default: 0] += thickness
            let sy = sourceY[link]!

            let x0 = s.maxX, x1 = t.minX, mid = (x0 + x1) / 2
            var path = Path()
            path.move(to: CGPoint(x: x0, y: sy))
            path.addCurve(to: CGPoint(x: x1, y: ty),
                          control1: CGPoint(x: mid, y: sy), control2: CGPoint(x: mid, y: ty))
            path.addLine(to: CGPoint(x: x1, y: ty + thickness))
            path.addCurve(to: CGPoint(x: x0, y: sy + thickness),
                          control1: CGPoint(x: mid, y: ty + thickness), control2: CGPoint(x: mid, y: sy + thickness))
            path.closeSubpath()
            bands.append(Band(path: path, color: Self.color(for: link.target)))
        }
    }
}

#Preview {
    SankeyView(links: [
        .init(source: "Applied", target: "Responded", value: 14),
        .init(source: "Applied", target: "Ghosted", value: 20),
        .init(source: "Applied", target: "Awaiting reply", value: 9),
        .init(source: "Responded", target: "Interviewed", value: 8),
        .init(source: "Responded", target: "Rejected", value: 6),
        .init(source: "Interviewed", target: "Offer", value: 2),
        .init(source: "Interviewed", target: "Rejected", value: 4),
        .init(source: "Interviewed", target: "In progress", value: 2),
        .init(source: "Offer", target: "Accepted", value: 1),
        .init(source: "Offer", target: "Deciding", value: 1),
    ])
    .frame(height: 300)
    .padding()
}
