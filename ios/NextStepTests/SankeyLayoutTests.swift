import CoreGraphics
import Testing
@testable import NextStep

/// The pipeline diagram's layout: columns, sizes, and labels that never collide.
@MainActor
struct SankeyLayoutTests {
    /// The shape `funnel_links` returned for the sample data in the app.
    private let links: [FunnelLink] = [
        .init(source: "Applied", target: "Responded", value: 2),
        .init(source: "Applied", target: "Awaiting reply", value: 2),
        .init(source: "Responded", target: "Interviewed", value: 1),
        .init(source: "Responded", target: "Rejected", value: 1),
        .init(source: "Interviewed", target: "Offer", value: 1),
        .init(source: "Offer", target: "Deciding", value: 1),
    ]
    private let size = CGSize(width: 338, height: 300)

    private func node(_ name: String, in layout: SankeyLayout) throws -> SankeyLayout.Node {
        try #require(layout.nodes.first { $0.name == name })
    }

    @Test func eachStageSitsOneColumnAfterTheFurthestStageFeedingIt() throws {
        let layout = SankeyLayout(links: links, size: size)
        let columns = try ["Applied", "Responded", "Interviewed", "Offer", "Deciding", "Rejected", "Awaiting reply"]
            .map { try node($0, in: layout).column }
        #expect(columns == [0, 1, 2, 3, 4, 2, 1])
    }

    @Test func nodeValueIsItsLargerFlow() throws {
        let layout = SankeyLayout(links: links, size: size)
        #expect(try node("Applied", in: layout).value == 4)
        #expect(try node("Responded", in: layout).value == 2)
        #expect(try node("Rejected", in: layout).value == 1)
    }

    @Test func nodeHeightsAreProportionalToFlow() throws {
        let layout = SankeyLayout(links: links, size: size)
        let applied = try node("Applied", in: layout).rect.height
        let responded = try node("Responded", in: layout).rect.height
        #expect(abs(applied - 2 * responded) < 0.5)
    }

    @Test func oneBandPerLink() {
        #expect(SankeyLayout(links: links, size: size).bands.count == links.count)
    }

    @Test func everythingFitsInsideTheCanvas() {
        let layout = SankeyLayout(links: links, size: size)
        let canvas = CGRect(origin: .zero, size: size)
        for node in layout.nodes {
            #expect(canvas.contains(node.rect), "\(node.name) is outside the canvas")
            #expect(canvas.contains(labelRect(node, layout)), "\(node.name)'s label is outside the canvas")
        }
    }

    /// Regression test: "Offer" and "Deciding" labels used to print on top of
    /// each other. Label boxes (at their widest) must never overlap each other
    /// or another node.
    @Test(arguments: [CGSize(width: 338, height: 300), CGSize(width: 300, height: 240)])
    func labelsNeverOverlap(size: CGSize) {
        let layout = SankeyLayout(links: links, size: size)
        let nodes = layout.nodes
        for (i, a) in nodes.enumerated() {
            for b in nodes[(i + 1)...] {
                #expect(!labelRect(a, layout).intersects(labelRect(b, layout)),
                        "labels of \(a.name) and \(b.name) overlap")
            }
            for b in nodes where b.name != a.name {
                #expect(!labelRect(a, layout).intersects(b.rect),
                        "label of \(a.name) covers \(b.name)")
            }
        }
    }

    @Test func longNamesAreShortenedForPhones() throws {
        let layout = SankeyLayout(links: links, size: size)
        #expect(try node("Awaiting reply", in: layout).displayName == "Waiting")
        #expect(try node("Offer", in: layout).displayName == "Offer")
    }

    @Test func noLinksMeansNothingToDraw() {
        let layout = SankeyLayout(links: [], size: size)
        #expect(layout.nodes.isEmpty)
        #expect(layout.bands.isEmpty)
    }

    @Test func zeroValueLinksAreIgnored() {
        let layout = SankeyLayout(links: [.init(source: "Applied", target: "Responded", value: 0)], size: size)
        #expect(layout.nodes.isEmpty)
    }

    /// The box a label may occupy: directly above its node, as wide as allowed.
    private func labelRect(_ node: SankeyLayout.Node, _ layout: SankeyLayout) -> CGRect {
        CGRect(x: node.rect.minX, y: node.rect.minY - SankeyLayout.labelGap - SankeyLayout.labelHeight,
               width: layout.labelWidth, height: SankeyLayout.labelHeight)
    }
}
