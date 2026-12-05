import SwiftUI

/// The species tick list: searchable, filterable, with the selected species on the right.
struct BrowseView: View {
    enum SeenFilter: String, CaseIterable, Identifiable {
        case all = "All", seen = "Seen", notSeen = "Not seen"
        var id: String { rawValue }
    }

    /// How the list is ordered. Remembered between launches.
    enum SortOrder: String, CaseIterable, Identifiable {
        case popular = "Most observed"
        case name = "Name (A–Z)"
        case scientific = "Scientific name (A–Z)"
        case taxonomic = "Taxonomic"
        case recentlySeen = "Recently seen"
        case rarest = "Rarest first"

        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .popular: "star"
            case .name: "textformat"
            case .scientific: "character.book.closed"
            case .taxonomic: "arrow.triangle.branch"
            case .recentlySeen: "clock"
            case .rarest: "diamond.fill"
            }
        }
        /// Shown in the footer: "6,880 species · sorted by …"
        var footer: String {
            switch self {
            case .popular: "most observed on iNaturalist first"
            case .name: "name, A–Z"
            case .scientific: "scientific name, A–Z"
            case .taxonomic: "order and family, as in the Tree"
            case .recentlySeen: "your most recent sightings first"
            case .rarest: "rarity (fewest wild sightings on iNaturalist first)"
            }
        }
    }

    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(AppNavigation.self) private var nav
    @Environment(RarityStore.self) private var rarityStore
    @State private var query = ""
    @State private var seenFilter: SeenFilter = .all
    @State private var threatenedOnly = false
    @AppStorage("speciesSort") private var sort: SortOrder = .popular

    /// The order filter lives in AppNavigation so the Tree screen can set it.
    private var order: String? { nav.orderFilter }

    var body: some View {
        @Bindable var nav = nav
        let seen = sightingStore.seenSpeciesIDs
        let list = sorted(filtered(seen: seen))

        HSplitView {
            VStack(spacing: 0) {
                filterBar
                Divider()
                if sort == .taxonomic {
                    // Grouped under "Bats · Chiroptera" headers.
                    List(selection: $nav.selectedSpeciesID) {
                        ForEach(groupedByOrder(list), id: \.order) { group in
                            Section {
                                ForEach(group.species) { row($0, seen: seen) }
                            } header: {
                                orderHeader(group.order, count: group.species.count)
                            }
                        }
                    }
                    .listStyle(.inset)
                } else {
                    List(list, selection: $nav.selectedSpeciesID) { row($0, seen: seen) }
                        .listStyle(.inset)
                }
                Divider()
                Text("\(list.count.formatted()) species · sorted by \(sort.footer)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
            .frame(minWidth: 320, idealWidth: 380, maxWidth: 520)

            Group {
                if let id = nav.selectedSpeciesID, let species = speciesStore.byID[id] {
                    SpeciesDetailView(species: species)
                        .id(id)
                } else {
                    ContentUnavailableView("Pick a species", systemImage: "pawprint",
                                           description: Text("Select an animal to see its details and log a sighting."))
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Search \(speciesStore.group.name.lowercased())")
        .navigationTitle("Species")
    }

    private var filterBar: some View {
        @Bindable var nav = nav
        return VStack(spacing: 6) {
            HStack {
                Picker("Show", selection: $seenFilter) {
                    ForEach(SeenFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                // Only Vulnerable, Endangered and Critically Endangered species.
                Toggle(isOn: $threatenedOnly) {
                    Label("Threatened", systemImage: "exclamationmark.shield")
                }
                .toggleStyle(.button)
                .labelStyle(.iconOnly)   // keeps the filter row compact
                .help("Show only threatened species (IUCN: Vulnerable, Endangered, Critically Endangered)")

                Spacer(minLength: 4)

                // "↑↓ Most observed" — click to choose another sort.
                Menu {
                    Picker("Sort by", selection: $sort) {
                        ForEach(SortOrder.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label(sort.rawValue, systemImage: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Sort the list")
            }

            // Menu items read "Bats · Chiroptera", sorted by the English name.
            Picker("Order", selection: $nav.orderFilter) {
                Text("All orders").tag(String?.none)
                Divider()
                ForEach(speciesStore.orders, id: \.self) { latin in
                    Text(speciesStore.english(latin).map { "\($0) · \(latin)" } ?? latin)
                        .tag(String?.some(latin))
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)
        }
        .padding(8)
    }

    // MARK: - Rows and headers

    private func row(_ species: Species, seen: Set<Int>) -> some View {
        SpeciesRow(species: species, isSeen: seen.contains(species.id))
            .tag(species.id)
    }

    private func orderHeader(_ latin: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(speciesStore.english(latin) ?? latin).fontWeight(.semibold)
            Text(latin).italic().foregroundStyle(.secondary)
            Spacer()
            Text(count.formatted()).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    // MARK: - Sorting

    private func sorted(_ list: [Species]) -> [Species] {
        // Ties are always broken by "most observed", so the order is predictable.
        func byPopularity(_ a: Species, _ b: Species) -> Bool {
            a.observationsCount != b.observationsCount
                ? a.observationsCount > b.observationsCount
                : a.id < b.id
        }
        switch sort {
        case .popular:
            return list   // the store already keeps species in this order
        case .name:
            return list.sorted {
                let r = $0.displayName.localizedStandardCompare($1.displayName)
                return r == .orderedSame ? byPopularity($0, $1) : r == .orderedAscending
            }
        case .scientific:
            return list.sorted { $0.scientificName < $1.scientificName }
        case .taxonomic:
            let rank = speciesStore.orderRank
            return list.sorted { a, b in
                let ra = rank[a.order ?? ""] ?? .max, rb = rank[b.order ?? ""] ?? .max
                if ra != rb { return ra < rb }
                if a.family != b.family { return (a.family ?? "~") < (b.family ?? "~") }
                return a.scientificName < b.scientificName
            }
        case .recentlySeen:
            let last = sightingStore.lastSeenDates
            return list.sorted { a, b in
                switch (last[a.id], last[b.id]) {
                case let (x?, y?): return x != y ? x > y : byPopularity(a, b)
                case (.some, nil): return true
                case (nil, .some): return false
                case (nil, nil): return byPopularity(a, b)
                }
            }
        case .rarest:
            // Rarity level first, then fewest wild sightings; species never photographed
            // in the wild come last within "Very rare" so the list starts with real, seeable ones.
            func key(_ s: Species) -> (Int, Int) {
                let n = rarityStore.wildSightings[s.id] ?? 0
                return (-(rarityStore.rarity(of: s)?.rawValue ?? 0), n == 0 ? Int.max : n)
            }
            return list.sorted { a, b in
                let ka = key(a), kb = key(b)
                return ka != kb ? ka < kb : byPopularity(a, b)
            }
        }
    }

    /// Splits an already taxonomically-sorted list into one group per order.
    private func groupedByOrder(_ list: [Species]) -> [(order: String, species: [Species])] {
        var groups: [(order: String, species: [Species])] = []
        for s in list {
            let key = s.order ?? "Other"
            if groups.last?.order == key {
                groups[groups.count - 1].species.append(s)
            } else {
                groups.append((key, [s]))
            }
        }
        return groups
    }

    private func filtered(seen: Set<Int>) -> [Species] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return speciesStore.species.filter { s in
            if let order, s.order != order { return false }
            if threatenedOnly, !(s.status?.isThreatened ?? false) { return false }
            switch seenFilter {
            case .all: break
            case .seen: if !seen.contains(s.id) { return false }
            case .notSeen: if seen.contains(s.id) { return false }
            }
            if q.isEmpty { return true }
            return s.scientificName.localizedCaseInsensitiveContains(q)
                || (s.commonName?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }
}

/// One line in the list: thumbnail, names, and a green tick if seen.
struct SpeciesRow: View {
    let species: Species
    let isSeen: Bool
    @Environment(RarityStore.self) private var rarityStore

    var body: some View {
        HStack(spacing: 10) {
            PhotoFrame(url: species.photoURL(.small), width: 56, height: 42).photoPreview(species)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(species.displayName).fontWeight(.medium).lineLimit(1)
                    if let status = species.status, status >= .nearThreatened { StatusBadge(status: status) }
                }
                Text(species.scientificName).font(.caption).italic()
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let rarity = rarityStore.rarity(of: species) { RarityBadge(rarity: rarity) }
            if isSeen {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .help("Seen")
            }
        }
        .padding(.vertical, 2)
    }
}

/// The WHOLE photo, never cropped, fitted inside a box of the given size.
/// If the photo's shape differs from the box, thin neutral bars fill the gap.
struct PhotoFrame: View {
    let url: URL?
    var width: CGFloat
    var height: CGFloat
    var cornerRadius: CGFloat = 6

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            Image(systemName: "pawprint").foregroundStyle(.tertiary)
        }
        .frame(width: width, height: height)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

/// A square photo for places that must be square or round (map pins, small icons).
/// It has to crop, so it keeps the TOP of the photo — where heads usually are —
/// instead of the middle.
struct SpeciesThumbnail: View {
    let url: URL?
    var size: CGFloat = 40

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
                .frame(width: size, height: size, alignment: .top)
        } placeholder: {
            Image(systemName: "pawprint").foregroundStyle(.tertiary)
        }
        .frame(width: size, height: size)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2))
    }
}
