import SwiftUI

/// Your life-list scoreboard.
struct ProgressScreen: View {
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(RarityStore.self) private var rarityStore
    @State private var showAllBadges = false

    var body: some View {
        // Only the current group (switch it in the toolbar).
        let seen = speciesStore.inCurrentGroup(sightingStore.seenSpeciesIDs)
        let mine = sightingStore.sightings.filter { speciesStore.isCurrent($0.speciesID) }
        let total = speciesStore.species.count
        let byOrder = orderStats(seen: seen)

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Headline number
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(seen.count) of \(total.formatted()) \(speciesStore.group.name.lowercased())")
                        .font(.system(size: 34, weight: .bold))
                    ProgressView(value: Double(seen.count), total: Double(max(total, 1)))
                    Text(percent(seen.count, total) + " of all known species")
                        .foregroundStyle(.secondary)
                }

                // Stat tiles
                HStack(spacing: 12) {
                    StatTile(value: mine.count, label: "Sightings", symbol: "binoculars")
                    StatTile(value: Set(mine.compactMap(\.country)).count, label: "Countries", symbol: "globe.europe.africa")
                    StatTile(value: byOrder.filter { $0.seen > 0 }.count, label: "Orders", symbol: "square.stack.3d.up")
                }

                if !mine.isEmpty {
                    yearListPanel(mine)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Countries map").font(.headline)
                        CountriesMap(counts: countryCounts(mine))
                    }
                }

                badgesPanel

                if mine.isEmpty {
                    ContentUnavailableView("No sightings yet", systemImage: "binoculars",
                                           description: Text("Open a species and press “I saw it!”, or drop a pin on the Map."))
                } else {
                    HStack(alignment: .top, spacing: 24) {
                        ordersPanel(byOrder)
                        VStack(alignment: .leading, spacing: 24) {
                            countriesPanel(seen: seen)
                            recentPanel
                        }
                        .frame(maxWidth: 360)
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle("Progress")
    }

    // MARK: - Panels

    /// Year list: species seen each year in this group, and how many were new for you (lifers).
    private func yearListPanel(_ mine: [Sighting]) -> some View {
        let valid = mine.filter { Calendar.current.component(.year, from: $0.date) > 1900 }
        var firstSeen: [Int: Date] = [:]
        for s in valid.sorted(by: { $0.date < $1.date }) where firstSeen[s.speciesID] == nil { firstSeen[s.speciesID] = s.date }
        let byYear = Dictionary(grouping: valid) { Calendar.current.component(.year, from: $0.date) }
        let rows = byYear.map { year, list in
            (year: year,
             species: Set(list.map(\.speciesID)).count,
             lifers: firstSeen.values.filter { Calendar.current.component(.year, from: $0) == year }.count)
        }.sorted { $0.year > $1.year }
        let maxCount = max(rows.map(\.species).max() ?? 1, 1)

        return VStack(alignment: .leading, spacing: 8) {
            Text("Year lists").font(.headline)
            ForEach(rows, id: \.year) { row in
                HStack(spacing: 10) {
                    Text(String(row.year)).font(.callout.monospacedDigit().weight(.semibold)).frame(width: 44, alignment: .leading)
                    GeometryReader { geo in
                        let w = geo.size.width
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.green.opacity(0.25))
                                .frame(width: max(6, w * Double(row.species) / Double(maxCount)))
                            Capsule().fill(Color.green)
                                .frame(width: max(row.lifers > 0 ? 6 : 0, w * Double(row.lifers) / Double(maxCount)))
                        }
                    }
                    .frame(height: 12)
                    Text("\(row.species) species · \(row.lifers) new")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 130, alignment: .trailing)
                }
            }
            Text("Light bar: species seen that year. Dark: new for you (first time ever).")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: 700, alignment: .leading)
    }

    /// Badges across all groups: earned first (newest first), then the closest ones.
    private var badgesPanel: some View {
        let badges = Badges.all(sightings: sightingStore.sightings, speciesStore: speciesStore, rarityStore: rarityStore)
        let earned = badges.filter { $0.earned != nil }.count
        let shown = showAllBadges ? badges : Array(badges.prefix(max(earned + 4, 12)))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Badges").font(.headline)
                Text("\(earned) of \(badges.count) earned · all groups").font(.callout).foregroundStyle(.secondary)
                Spacer()
                if badges.count > shown.count || showAllBadges {
                    Button(showAllBadges ? "Show fewer" : "Show all \(badges.count)") { showAllBadges.toggle() }
                        .buttonStyle(.link)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading, spacing: 12) {
                ForEach(shown) { BadgeTile(badge: $0) }
            }
        }
    }

    private func ordersPanel(_ stats: [(order: String, seen: Int, total: Int)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("By order").font(.headline)
            ForEach(stats, id: \.order) { s in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(speciesStore.english(s.order) ?? s.order)
                            .fontWeight(s.seen > 0 ? .semibold : .regular)
                        Text(s.order).italic().foregroundStyle(.secondary)
                        Spacer()
                        Text("\(s.seen) / \(s.total)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    ProgressView(value: Double(s.seen), total: Double(max(s.total, 1)))
                        .tint(s.seen > 0 ? .green : .gray)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func countriesPanel(seen: Set<Int>) -> some View {
        // species count per country
        var perCountry: [String: Set<Int>] = [:]
        for s in sightingStore.sightings where speciesStore.isCurrent(s.speciesID) {
            perCountry[s.country ?? "Unknown", default: []].insert(s.speciesID)
        }
        let rows = perCountry.map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }

        return VStack(alignment: .leading, spacing: 8) {
            Text("Countries").font(.headline)
            ForEach(rows, id: \.0) { country, count in
                HStack {
                    Text(country)
                    Spacer()
                    Text("\(count) species").foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
    }

    private var recentPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent sightings").font(.headline)
            ForEach(sightingStore.sightings.filter { speciesStore.isCurrent($0.speciesID) }.sorted { $0.date > $1.date }.prefix(10)) { s in
                let species = speciesStore.byID[s.speciesID]
                HStack(spacing: 8) {
                    SpeciesThumbnail(url: species?.photoURL(.small), size: 32).photoPreview(species)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(species?.displayName ?? "Unknown").font(.callout.weight(.medium))
                        Text("\(s.displayPlace) · \(s.date.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    /// Country → number of species seen there (this group).
    private func countryCounts(_ mine: [Sighting]) -> [String: Int] {
        Dictionary(grouping: mine) { $0.country ?? "Unknown" }.mapValues { Set($0.map(\.speciesID)).count }
    }

    /// Seen/total for every order, biggest orders first.
    private func orderStats(seen: Set<Int>) -> [(order: String, seen: Int, total: Int)] {
        var totals: [String: (seen: Int, total: Int)] = [:]
        for s in speciesStore.species {
            let key = s.order ?? "Other"
            var t = totals[key, default: (0, 0)]
            t.total += 1
            if seen.contains(s.id) { t.seen += 1 }
            totals[key] = t
        }
        return totals.map { (order: $0.key, seen: $0.value.seen, total: $0.value.total) }
            .sorted { ($0.seen, $0.total) > ($1.seen, $1.total) }
    }

    private func percent(_ a: Int, _ b: Int) -> String {
        guard b > 0 else { return "0%" }
        return (Double(a) / Double(b)).formatted(.percent.precision(.fractionLength(1)))
    }
}

struct StatTile: View {
    let value: Int
    let label: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(.tint)
            Text("\(value)").font(.title.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}
