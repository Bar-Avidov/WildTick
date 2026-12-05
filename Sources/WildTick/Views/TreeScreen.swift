import SwiftUI

/// A cladogram (branching tree) of the mammal orders, built from iNaturalist's
/// classification. Branches leading to orders you've seen are drawn in green.
/// Click an order to browse its species.
struct TreeScreen: View {
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(AppNavigation.self) private var nav

    private let rowHeight: CGFloat = 40
    private let columnWidth: CGFloat = 130
    private let leafLabelWidth: CGFloat = 430

    var body: some View {
        if let tree = speciesStore.orderTree() {
            let stats = orderStats()
            let layout = TreeLayout(root: tree, rowHeight: rowHeight, columnWidth: columnWidth)

            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 20) {
                    header(stats)
                    ZStack(alignment: .topLeading) {
                        branches(layout, stats)
                        ForEach(layout.placed) { p in
                            if p.node.isLeaf { leafLabel(p, stats) } else { cladeLabel(p, stats) }
                        }
                    }
                    .frame(width: layout.leafX + leafLabelWidth, height: layout.height, alignment: .topLeading)
                }
                .padding(24)
            }
            .navigationTitle("Tree")
        } else {
            ContentUnavailableView {
                Label("Tree not loaded yet", systemImage: "arrow.triangle.branch")
            } description: {
                Text("The order names and tree come from iNaturalist. Check your internet connection.")
            } actions: {
                Button("Try again") { Task { await speciesStore.loadTaxonomy(forceDownload: true) } }
            }
        }
    }

    // MARK: - Pieces

    private func header(_ stats: [String: (seen: Int, total: Int)]) -> some View {
        let ordersSeen = stats.values.filter { $0.seen > 0 }.count
        return VStack(alignment: .leading, spacing: 6) {
            Text("Tree of \(speciesStore.group.name.lowercased()) orders").font(.title2.bold())
            Text("You've seen \(ordersSeen) of \(stats.count) orders. Green branches lead to orders you've seen — click an order to browse its species.")
                .foregroundStyle(.secondary)
            Text("Based on iNaturalist's classification. Where it doesn't say which orders are closest relatives, they fan out from one point.")
                .font(.caption).foregroundStyle(.tertiary)
        }
    }

    /// All the lines. Each node draws the "elbow" from its parent down/up and across to itself.
    private func branches(_ layout: TreeLayout, _ stats: [String: (seen: Int, total: Int)]) -> some View {
        Canvas { ctx, _ in
            // grey first, green on top
            for activePass in [false, true] {
                for p in layout.placed {
                    let active = seen(p.node, stats) > 0
                    guard active == activePass else { continue }
                    var path = Path()
                    path.move(to: CGPoint(x: p.parentX, y: p.parentY))
                    path.addLine(to: CGPoint(x: p.parentX, y: p.y))
                    path.addLine(to: CGPoint(x: p.x, y: p.y))
                    ctx.stroke(path,
                               with: .color(active ? .green : .gray.opacity(0.45)),
                               style: StrokeStyle(lineWidth: active ? 3 : 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .frame(width: layout.leafX, height: layout.height)
    }

    /// A big branch (e.g. Laurasiatheria): Latin above its line, English below.
    private func cladeLabel(_ p: TreeLayout.Placed, _ stats: [String: (seen: Int, total: Int)]) -> some View {
        let width = max(p.x - p.parentX - 8, 40)
        let s = seen(p.node, stats), t = total(p.node, stats)
        return VStack(alignment: .leading, spacing: 6) {
            Text(p.node.taxon.name)
                .font(.caption.weight(.semibold))
            Text(p.node.taxon.commonName ?? "")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(width: width, alignment: .leading)
        .offset(x: p.parentX + 6, y: p.y - 17)
        .help("\(p.node.taxon.displayName) (\(p.node.taxon.name)) — \(s) of \(t.formatted()) species seen")
    }

    /// An order at the right edge: dot, English, Latin, count and a small bar. Clickable.
    private func leafLabel(_ p: TreeLayout.Placed, _ stats: [String: (seen: Int, total: Int)]) -> some View {
        let latin = p.node.taxon.name
        let s = stats[latin] ?? (0, 0)
        return Button {
            nav.orderFilter = latin
            nav.screen = .species
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(s.seen > 0 ? Color.green : Color.gray.opacity(0.45))
                    .frame(width: 9, height: 9)
                Text(p.node.taxon.commonName ?? latin)
                    .fontWeight(s.seen > 0 ? .semibold : .regular)
                    .lineLimit(1)
                Text(latin).italic().foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 8)
                Text("\(s.seen) / \(s.total.formatted())")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                ProgressView(value: Double(s.seen), total: Double(max(s.total, 1)))
                    .tint(.green)
                    .frame(width: 60)
            }
            .font(.callout)
            .frame(width: leafLabelWidth - 16, height: rowHeight - 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: p.x + 4, y: p.y - (rowHeight - 6) / 2)
        .help("Show \(p.node.taxon.displayName) in the species list")
    }

    // MARK: - Counting

    /// Latin order name → (species seen, species total).
    private func orderStats() -> [String: (seen: Int, total: Int)] {
        let seen = sightingStore.seenSpeciesIDs
        var result: [String: (seen: Int, total: Int)] = [:]
        for s in speciesStore.species {
            guard let order = s.order else { continue }
            var r = result[order, default: (0, 0)]
            r.total += 1
            if seen.contains(s.id) { r.seen += 1 }
            result[order] = r
        }
        return result
    }

    private func seen(_ n: TreeNode, _ stats: [String: (seen: Int, total: Int)]) -> Int {
        n.leaves.reduce(0) { $0 + (stats[$1.name]?.seen ?? 0) }
    }

    private func total(_ n: TreeNode, _ stats: [String: (seen: Int, total: Int)]) -> Int {
        n.leaves.reduce(0) { $0 + (stats[$1.name]?.total ?? 0) }
    }
}

/// Works out where every node of the tree goes on screen.
/// Leaves (orders) get one row each, all lined up on the right.
/// A branch sits halfway between its first and last child, one column per level.
struct TreeLayout {
    struct Placed: Identifiable {
        let node: TreeNode
        let x: CGFloat
        let y: CGFloat
        let parentX: CGFloat
        let parentY: CGFloat
        var id: Int { node.id }
    }

    let placed: [Placed]
    let leafX: CGFloat
    let height: CGFloat

    init(root: TreeNode, rowHeight: CGFloat, columnWidth: CGFloat) {
        func depth(_ n: TreeNode) -> Int { n.isLeaf ? 0 : 1 + (n.children.map(depth).max() ?? 0) }
        let leafX = CGFloat(depth(root) + 1) * columnWidth

        var nextRow = 0
        var result: [Placed] = []

        // Returns the node's y; records the node once its children are placed.
        func place(_ n: TreeNode, level: Int) -> (x: CGFloat, y: CGFloat) {
            let x = n.isLeaf ? leafX : CGFloat(level + 1) * columnWidth
            if n.isLeaf {
                let y = (CGFloat(nextRow) + 0.5) * rowHeight
                nextRow += 1
                return (x, y)
            }
            let kids = n.children.map { ($0, place($0, level: level + 1)) }
            let y = (kids.first!.1.y + kids.last!.1.y) / 2
            for (child, pos) in kids {
                result.append(Placed(node: child, x: pos.x, y: pos.y, parentX: x, parentY: y))
            }
            return (x, y)
        }

        let rootPos = place(root, level: 0)
        // The root gets a short stem coming in from the left edge.
        result.append(Placed(node: root, x: rootPos.x, y: rootPos.y, parentX: 0, parentY: rootPos.y))

        self.placed = result
        self.leafX = leafX
        self.height = CGFloat(nextRow) * rowHeight
    }
}
