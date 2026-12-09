import SwiftUI

/// A milestone you earn from your sightings — e.g. "100 species", "First bird",
/// "Big Day: 20 species in one day". Worked out from your sightings every time,
/// so editing or deleting a sighting updates them, with the date each was earned.
struct Badge: Identifiable {
    let id: String
    let title: String
    /// What it's for, e.g. "See 100 species (any group)".
    let detail: String
    let symbol: String
    let color: Color
    /// When you earned it; nil = not yet.
    let earned: Date?
    /// For badges not earned yet: how far along (e.g. 34 of 50).
    var progress: (done: Int, goal: Int)? = nil
}

enum Badges {
    /// All badges, earned ones first (newest first), then the closest to earning.
    @MainActor static func all(sightings: [Sighting], speciesStore: SpeciesStore, rarityStore: RarityStore) -> [Badge] {
        let sorted = sightings.filter { Calendar.current.component(.year, from: $0.date) > 1900 }
            .sorted { $0.date < $1.date }
        var badges: [Badge] = []

        // 1. Species milestones (all groups together).
        var seen = Set<Int>(), reached: [Int: Date] = [:]
        let speciesGoals = [1, 10, 25, 50, 100, 250, 500, 1000]
        for s in sorted where seen.insert(s.speciesID).inserted {
            if speciesGoals.contains(seen.count) { reached[seen.count] = s.date }
        }
        for goal in speciesGoals {
            badges.append(Badge(id: "species-\(goal)", title: goal == 1 ? "First Tick" : "\(goal) Species",
                                detail: goal == 1 ? "Log your first species" : "See \(goal) species (any group)",
                                symbol: "checkmark.seal.fill", color: .green, earned: reached[goal],
                                progress: (seen.count, goal)))
        }

        // 2. The first of each group.
        for g in SpeciesGroup.all {
            let first = sorted.first { speciesStore.byID[$0.speciesID]?.groupID == g.id }
            let noun = g.name.lowercased().dropLast()   // "bird"
            badges.append(Badge(id: "first-\(g.id)", title: "First \(noun.capitalized)",
                                detail: "Log your first \(noun)", symbol: g.symbol + ".fill",
                                color: .teal, earned: first?.date))
        }

        // 3. Countries and continents.
        var countries = Set<String>(), countryReached: [Int: Date] = [:]
        let countryGoals = [3, 5, 10, 20, 30]
        for s in sorted {
            guard let c = s.country, countries.insert(c).inserted else { continue }
            if countryGoals.contains(countries.count) { countryReached[countries.count] = s.date }
        }
        for goal in countryGoals {
            badges.append(Badge(id: "countries-\(goal)", title: "\(goal) Countries",
                                detail: "Log wildlife in \(goal) countries", symbol: "globe.europe.africa.fill",
                                color: .blue, earned: countryReached[goal], progress: (countries.count, goal)))
        }
        var continents = Set<Continent>(), continentReached: [Int: Date] = [:]
        for s in sorted where continents.insert(Continent.at(lat: s.latitude, lng: s.longitude)).inserted {
            if [2, 4, 6].contains(continents.count) { continentReached[continents.count] = s.date }
        }
        for goal in [2, 4, 6] {
            badges.append(Badge(id: "continents-\(goal)", title: "\(goal) Continents",
                                detail: "Log wildlife on \(goal) continents", symbol: "airplane",
                                color: .indigo, earned: continentReached[goal], progress: (continents.count, goal)))
        }

        // 4. Big Day: most species in one day.
        let byDay = Dictionary(grouping: sorted) { Visit.dayString($0.date) }
        let dayCounts = byDay.map { (date: $0.value[0].date, count: Set($0.value.map(\.speciesID)).count) }
            .sorted { $0.date < $1.date }
        let best = dayCounts.map(\.count).max() ?? 0
        for goal in [5, 10, 20, 40] {
            badges.append(Badge(id: "bigday-\(goal)", title: "Big Day \(goal)",
                                detail: "See \(goal) species in a single day", symbol: "sun.max.fill",
                                color: .orange, earned: dayCounts.first { $0.count >= goal }?.date,
                                progress: (best, goal)))
        }

        // 5. Rare and threatened.
        func firstSighting(where test: (Species) -> Bool) -> Date? {
            sorted.first { s in speciesStore.byID[s.speciesID].map(test) ?? false }?.date
        }
        badges.append(Badge(id: "rare", title: "Rare Find", detail: "See a Rare species (◆◆◆◆)",
                            symbol: "diamond.fill", color: .purple,
                            earned: firstSighting { (rarityStore.rarity(of: $0)?.rawValue ?? 0) >= 4 }))
        badges.append(Badge(id: "very-rare", title: "Very Rare Find", detail: "See a Very rare species (◆◆◆◆◆)",
                            symbol: "sparkles", color: .orange,
                            earned: firstSighting { rarityStore.rarity(of: $0) == .veryRare }))
        badges.append(Badge(id: "endangered", title: "On the Brink", detail: "See an Endangered or Critically Endangered species",
                            symbol: "exclamationmark.triangle.fill", color: .red,
                            earned: firstSighting { ($0.status ?? .dataDeficient) >= .endangered }))
        var threatened = Set<Int>(), threatenedDate: Date?
        for s in sorted where speciesStore.byID[s.speciesID]?.status?.isThreatened == true {
            if threatened.insert(s.speciesID).inserted, threatened.count == 10 { threatenedDate = s.date }
        }
        badges.append(Badge(id: "threatened-10", title: "Red List 10", detail: "See 10 threatened species (VU, EN or CR)",
                            symbol: "heart.fill", color: .red, earned: threatenedDate, progress: (threatened.count, 10)))

        // 6. Big Year: most new species (lifers) in one calendar year.
        var firstSeen: [Int: Date] = [:]
        for s in sorted where firstSeen[s.speciesID] == nil { firstSeen[s.speciesID] = s.date }
        let lifersByYear = Dictionary(grouping: firstSeen.values) { Calendar.current.component(.year, from: $0) }
        let bestYear = lifersByYear.values.map(\.count).max() ?? 0
        for goal in [25, 100] {
            let year = lifersByYear.filter { $0.value.count >= goal }.keys.min()
            let date = year.flatMap { y in lifersByYear[y]?.sorted()[goal - 1] }
            badges.append(Badge(id: "bigyear-\(goal)", title: "Big Year \(goal)",
                                detail: "See \(goal) new species in one calendar year", symbol: "calendar",
                                color: .pink, earned: date, progress: (bestYear, goal)))
        }

        // 7. Completed checklists: one badge each.
        let seenIDs = Set(sorted.map(\.speciesID))
        var completedAny = false
        for list in Checklist.all {
            let items = list.items(in: speciesStore)
            guard !items.isEmpty, items.allSatisfy({ $0.isSeen(seenIDs) }) else { continue }
            completedAny = true
            // Earned when the last entry was ticked: for each entry its first sighting; the latest of those.
            let date = items.compactMap { item in
                item.species.compactMap { sp in firstSeen[sp.id] }.min()
            }.max()
            badges.append(Badge(id: "list-\(list.id)", title: list.title, detail: "Completed the \(list.title) checklist",
                                symbol: "trophy.fill", color: .yellow, earned: date))
        }
        if !completedAny {
            badges.append(Badge(id: "list-any", title: "Completionist", detail: "Complete any checklist",
                                symbol: "trophy.fill", color: .yellow, earned: nil))
        }

        let earned = badges.filter { $0.earned != nil }.sorted { $0.earned! > $1.earned! }
        let locked = badges.filter { $0.earned == nil }.sorted { a, b in
            let pa = a.progress.map { Double($0.done) / Double($0.goal) } ?? 0
            let pb = b.progress.map { Double($0.done) / Double($0.goal) } ?? 0
            return pa > pb
        }
        return earned + locked
    }
}

/// One badge: icon in a coloured circle (grey if not earned yet), title, date or progress.
struct BadgeTile: View {
    let badge: Badge

    var body: some View {
        let earned = badge.earned != nil
        VStack(spacing: 6) {
            Image(systemName: badge.symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(earned ? .white : Color.secondary.opacity(0.6))
                .frame(width: 50, height: 50)
                .background(earned ? badge.color.gradient : Color.secondary.opacity(0.12).gradient, in: Circle())
            Text(badge.title).font(.callout.weight(.semibold)).lineLimit(1)
                .foregroundStyle(earned ? .primary : .secondary)
            if let date = badge.earned {
                Text(date.formatted(.dateTime.day().month(.abbreviated).year()))
                    .font(.caption).foregroundStyle(.secondary)
            } else if let p = badge.progress {
                ProgressView(value: Double(min(p.done, p.goal)), total: Double(p.goal))
                    .tint(badge.color).frame(width: 80)
                Text("\(min(p.done, p.goal)) / \(p.goal)").font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
            } else {
                Text("Not yet").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .frame(width: 120, height: 130)
        .help(badge.detail)
    }
}
