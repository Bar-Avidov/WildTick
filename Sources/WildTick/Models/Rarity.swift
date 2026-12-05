import SwiftUI

/// How rare a species is to see in the wild, 1 (common) to 5 (very rare).
///
/// The formula, from public iNaturalist data:
/// 1. Count the species' verified **wild** sightings on iNaturalist (zoo photos excluded —
///    the Giant Panda has 1,595 photos but only 32 wild).
/// 2. Each level is 10× fewer sightings:
///      5,000 or more → 1 Common · 500+ → 2 Uncommon · 50+ → 3 Scarce · 5+ → 4 Rare · under 5 → 5 Very rare
/// 3. Endangered or Critically Endangered (IUCN) → one level rarer, since numbers are low
///    even where people do look (e.g. Tiger: Uncommon → Scarce).
enum Rarity: Int, Comparable, CaseIterable {
    case common = 1, uncommon, scarce, rare, veryRare

    init(wildSightings n: Int, status: ConservationStatus?) {
        var level = n >= 5000 ? 1 : n >= 500 ? 2 : n >= 50 ? 3 : n >= 5 ? 4 : 5
        if let status, status >= .endangered { level += 1 }
        self = Rarity(rawValue: min(level, 5))!
    }

    static func < (a: Rarity, b: Rarity) -> Bool { a.rawValue < b.rawValue }

    var name: String {
        switch self {
        case .common: "Common"
        case .uncommon: "Uncommon"
        case .scarce: "Scarce"
        case .rare: "Rare"
        case .veryRare: "Very rare"
        }
    }

    var color: Color {
        switch self {
        case .common: .gray
        case .uncommon: .green
        case .scarce: .blue
        case .rare: .purple
        case .veryRare: .orange
        }
    }
}

/// Five little diamonds, filled up to the rarity level. `long` adds the name and the count.
struct RarityBadge: View {
    let rarity: Rarity
    var wildSightings: Int? = nil
    var long = false

    var body: some View {
        HStack(spacing: long ? 6 : 3) {
            HStack(spacing: long ? 2 : 1) {
                ForEach(1...5, id: \.self) { i in
                    Image(systemName: i <= rarity.rawValue ? "diamond.fill" : "diamond")
                        .foregroundStyle(i <= rarity.rawValue ? rarity.color : Color.secondary.opacity(0.35))
                }
            }
            .font(long ? .callout : .system(size: 7))
            if long {
                Text(rarity.name).font(.callout.weight(.semibold)).foregroundStyle(rarity.color)
                if let n = wildSightings {
                    Text("· \(n == 0 ? "no" : n.formatted()) wild sighting\(n == 1 ? "" : "s") on iNaturalist")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .help("Rarity \(rarity.rawValue)/5 · \(rarity.name) — from the number of wild sightings on iNaturalist\(wildSightings.map { " (\($0.formatted()))" } ?? ""), one level rarer if Endangered or Critically Endangered.")
    }
}
