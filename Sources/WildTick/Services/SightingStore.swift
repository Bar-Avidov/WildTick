import Foundation
import Observation
import CoreLocation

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

    /// Your sightings grouped by day + area (park), newest first.
    var visits: [Visit] {
        Dictionary(grouping: sightings, by: Visit.key(for:))
            .map { Visit(id: $0.key, sightings: $0.value.sorted { $0.speciesID < $1.speciesID }) }
            .sorted { $0.date != $1.date ? $0.date > $1.date : $0.placeName < $1.placeName }
    }

    /// Consecutive days in the same area, newest first (see `Stay`).
    var stays: [Stay] { Stay.group(visits) }

    /// The area of your nearest earlier sighting within 5 km — used when Apple Maps
    /// doesn't know a park there (you typed "Makhtesh Ramon" once → suggested next time).
    func nearbyArea(_ c: CLLocationCoordinate2D, within metres: Double = 5_000) -> String? {
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        return sightings
            .compactMap { s -> (String, Double)? in
                guard let a = s.area, !a.isEmpty else { return nil }
                return (a, here.distance(from: CLLocation(latitude: s.latitude, longitude: s.longitude)))
            }
            .filter { $0.1 <= metres }
            .min { $0.1 < $1.1 }?.0
    }

    /// The area for a pin: the park Apple Maps finds, else one you used nearby, else the town.
    func area(for spot: Places.Spot, at c: CLLocationCoordinate2D) -> String {
        spot.area ?? nearbyArea(c) ?? spot.town ?? ""
    }

    /// Once, in the background: look up the area of older sightings that don't have one yet.
    /// One Apple Maps lookup per distinct spot, a second apart.
    func fillMissingAreas() async {
        // Park rules v3 (no malls or business parks, 5 km): redo the automatic guesses once.
        if UserDefaults.standard.integer(forKey: "areaRulesVersion") < 3 {
            for i in sightings.indices { sightings[i].area = nil }
            UserDefaults.standard.set(3, forKey: "areaRulesVersion")
        }
        let missing = sightings.filter { $0.area == nil }
        guard !missing.isEmpty else { return }
        let spots = Dictionary(grouping: missing) { "\($0.latitude),\($0.longitude)" }
        for (_, group) in spots {
            let c = group[0].coordinate
            let spot = await Places.describeSpot(c)
            let area = self.area(for: spot, at: c)
            for s in group {
                guard let i = sightings.firstIndex(where: { $0.id == s.id }) else { continue }
                sightings[i].area = area
                if sightings[i].country == nil { sightings[i].country = spot.country }
            }
            save()
            try? await Task.sleep(for: .seconds(1))
        }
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
