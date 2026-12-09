import SwiftUI

/// Fix a wrong ID: swap the species of one sighting, keeping its date, pin, park and notes.
/// Shows how often the current species was recorded near the pin on iNaturalist, and its
/// relatives (same family) that were — e.g. "Gray Brocket" (Venezuela) in Iberá →
/// Southern Brown Brocket.
struct ChangeSpeciesSheet: View {
    let sighting: Sighting
    @Environment(\.dismiss) private var dismiss
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(ExploreStore.self) private var exploreStore

    @State private var picked: Species?
    @State private var query = ""

    private static let radiusKm = 50

    private var current: Species? { speciesStore.byID[sighting.speciesID] }
    private var group: SpeciesGroup? { current?.groupID.flatMap(SpeciesGroup.with(id:)) }
    private var target: ExploreTarget {
        .point(latitude: sighting.latitude, longitude: sighting.longitude,
               radiusKm: Self.radiusKm, name: sighting.displayPlace)
    }
    private var key: String? { group.map { ExploreStore.speciesKey(target, groupID: $0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text("Change species").font(.title2.bold())
                Text("\(sighting.displayPlace) · \(sighting.date.formatted(date: .long, time: .omitted))")
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 16)

            Form {
                if let current {
                    Section("Logged as") {
                        row(current, count: nearbyCount(current.id), selectable: false)
                        if let key, exploreStore.speciesCounts[key] != nil, nearbyCount(current.id) == 0 {
                            Label("No iNaturalist records of \(current.displayName) within \(Self.radiusKm) km of this pin — it may be the wrong species.",
                                  systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange).font(.callout)
                        }
                    }
                }

                Section {
                    if let key, exploreStore.loading.contains(key) {
                        HStack { ProgressView().controlSize(.small); Text("Asking iNaturalist…").foregroundStyle(.secondary) }
                    } else if relatives.isEmpty {
                        Text("No other \(current?.family ?? "family") species recorded here. Search by name below.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(relatives, id: \.species.id) { item in
                            row(item.species, count: item.count, selectable: true)
                        }
                    }
                } header: {
                    Text("Relatives recorded within \(Self.radiusKm) km\(current?.family.map { " (\($0))" } ?? "")")
                }

                Section("Or search any species") {
                    VStack(alignment: .leading, spacing: 4) {
                        SearchBox(prompt: "Type a name, e.g. Southern Brown Brocket", text: $query)
                        ForEach(query.count >= 2 ? Array(speciesStore.searchAll(query, limit: 8)) : [], id: \.id) { s in
                            row(s, count: nearbyCount(s.id), selectable: true)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if let picked {
                    Text("→ \(picked.displayName)").fontWeight(.medium).lineLimit(1)
                }
                Button("Change", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(picked == nil || picked?.id == sighting.speciesID)
            }
            .padding(16)
        }
        .fitAboveDock(width: 560, idealHeight: 720)
        .task(id: key) {
            if let group { await exploreStore.loadSpecies(in: target, groupID: group.id) }
        }
    }

    /// Same family, recorded near the pin, most observed first.
    private var relatives: [(species: Species, count: Int)] {
        guard let key, let family = current?.family else { return [] }
        return (exploreStore.speciesCounts[key] ?? []).compactMap { c in
            guard c.taxonID != sighting.speciesID, let s = speciesStore.byID[c.taxonID], s.family == family else { return nil }
            return (s, c.count)
        }
    }

    /// iNaturalist records within the radius; nil if not known (other group or still loading).
    private func nearbyCount(_ id: Int) -> Int? {
        guard let key, let counts = exploreStore.speciesCounts[key],
              speciesStore.byID[id]?.groupID == group?.id else { return nil }
        return counts.first { $0.taxonID == id }?.count ?? 0
    }

    private func row(_ s: Species, count: Int?, selectable: Bool) -> some View {
        let isPicked = picked?.id == s.id
        return Button { if selectable { picked = s } } label: {
            HStack(spacing: 10) {
                SpeciesThumbnail(url: s.photoURL(.small), size: 40).photoPreview(s)
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.displayName).fontWeight(.medium)
                    Text(s.scientificName).font(.caption).italic().foregroundStyle(.secondary)
                }
                Spacer()
                if let count {
                    Text(count == 0 ? "not recorded here" : "\(count) records here")
                        .font(.caption).foregroundStyle(count == 0 ? .orange : .secondary)
                }
                if selectable {
                    Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isPicked ? Color.accentColor : .secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!selectable)
    }

    private func save() {
        guard let picked else { return }
        // Already logged the new species on the same day at the same place? Then this one is a duplicate.
        let duplicate = sightingStore.sightings.contains {
            $0.id != sighting.id && $0.speciesID == picked.id && Visit.key(for: $0) == Visit.key(for: sighting)
        }
        if duplicate {
            sightingStore.delete(sighting)
        } else {
            var changed = sighting
            changed.speciesID = picked.id
            sightingStore.update(changed)
        }
        dismiss()
    }
}
