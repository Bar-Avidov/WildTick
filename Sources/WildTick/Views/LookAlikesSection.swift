import SwiftUI

/// "Often confused with": a row of species cards that people on iNaturalist
/// most often mix up with this one. Click a card to open that species.
struct LookAlikesSection: View {
    let species: Species
    @Environment(SimilarStore.self) private var similarStore
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(AppNavigation.self) private var nav

    var body: some View {
        // Only look-alikes in our list (mammals), most-confused first, at most 8.
        let items = (similarStore.lookAlikes[species.id] ?? [])
            .compactMap { la in speciesStore.byID[la.id].map { (species: $0, count: la.count) } }
            .prefix(8)
        let seen = sightingStore.seenSpeciesIDs

        VStack(alignment: .leading, spacing: 8) {
            if similarStore.lookAlikes[species.id] == nil && !similarStore.failed.contains(species.id) {
                Divider()
                Text("Often confused with").font(.headline)
                ProgressView().controlSize(.small)
            } else if !items.isEmpty {
                Divider()
                Text("Often confused with").font(.headline)
                Text("Species iNaturalist users most often mix up with the \(species.displayName).")
                    .font(.caption).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(items, id: \.species.id) { item in
                            card(item.species, count: item.count, isSeen: seen.contains(item.species.id))
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .task { await similarStore.load(species.id) }
    }

    private func card(_ s: Species, count: Int, isSeen: Bool) -> some View {
        Button {
            nav.show(species: s.id)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    PhotoFrame(url: s.photoURL(.small), width: 120, height: 90, cornerRadius: 8).photoPreview(s)
                    if isSeen {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.white, .green)
                            .font(.title3)
                            .padding(4)
                    }
                }
                HStack(spacing: 4) {
                    Text(s.displayName).font(.callout.weight(.medium)).lineLimit(1)
                    if let status = s.status, status >= .nearThreatened { StatusBadge(status: status) }
                }
                Text(s.scientificName).font(.caption).italic().foregroundStyle(.secondary).lineLimit(1)
                Text("confused \(count)×").font(.caption2).foregroundStyle(.tertiary)
            }
            .frame(width: 120, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(s.displayName)")
    }
}
