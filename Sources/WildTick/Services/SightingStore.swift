import Foundation
import Observation

/// Your life list. Every change is saved straight away to sightings.json.
@MainActor @Observable
final class SightingStore {
    private(set) var sightings: [Sighting] = []
    private let fileName = "sightings.json"

    init() {
        sightings = Storage.load([Sighting].self, from: fileName) ?? []
    }

    /// The set of species you've ticked (seen at least once).
    var seenSpeciesIDs: Set<Int> { Set(sightings.map(\.speciesID)) }

    /// Species id → date of your most recent sighting of it.
    var lastSeenDates: [Int: Date] {
        sightings.reduce(into: [:]) { result, s in
            if let d = result[s.speciesID], d >= s.date { return }
            result[s.speciesID] = s.date
        }
    }

    /// Countries you've logged at least one sighting in.
    var countries: Set<String> { Set(sightings.compactMap(\.country)) }

    func sightings(of speciesID: Int) -> [Sighting] {
        sightings.filter { $0.speciesID == speciesID }.sorted { $0.date > $1.date }
    }

    /// Your sightings grouped by day + place, newest first.
    var visits: [Visit] {
        Dictionary(grouping: sightings, by: Visit.key(for:))
            .map { Visit(id: $0.key, sightings: $0.value.sorted { $0.speciesID < $1.speciesID }) }
            .sorted { $0.date != $1.date ? $0.date > $1.date : $0.placeName < $1.placeName }
    }

    /// Several changes in one go (one save): used when a whole visit is edited.
    func apply(adding added: [Sighting], updating updated: [Sighting], deleting deleted: Set<UUID>) {
        sightings.removeAll { deleted.contains($0.id) }
        for u in updated {
            if let i = sightings.firstIndex(where: { $0.id == u.id }) { sightings[i] = u }
        }
        sightings += added
        save()
    }

    func add(_ sighting: Sighting) {
        sightings.append(sighting)
        save()
    }

    func update(_ sighting: Sighting) {
        guard let i = sightings.firstIndex(where: { $0.id == sighting.id }) else { return }
        sightings[i] = sighting
        save()
    }

    func delete(_ sighting: Sighting) {
        sightings.removeAll { $0.id == sighting.id }
        save()
    }

    private func save() {
        Storage.save(sightings, to: fileName)
    }
}
