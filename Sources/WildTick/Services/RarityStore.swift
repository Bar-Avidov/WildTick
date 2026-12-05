import Foundation
import Observation

/// Wild sightings per species, for the rarity score (see Rarity.swift).
/// One download per group (mammals ~10 requests, birds/reptiles ~20–25, one per second),
/// saved to rarity-<group>.json and refreshed every 60 days.
@MainActor @Observable
final class RarityStore {
    private struct Saved: Codable {
        let fetched: Date
        let wildSightings: [Int: Int]
    }

    /// Wild sightings per species, all groups together.
    private(set) var wildSightings: [Int: Int] = [:]
    /// Groups whose counts are here.
    private(set) var loadedGroups: Set<Int> = []
    private var fetchedAt: [Int: Date] = [:]
    private var inFlight: Set<Int> = []

    private func fileName(_ groupID: Int) -> String { "rarity-\(groupID).json" }

    init() {
        for g in SpeciesGroup.all {
            if let saved = Storage.load(Saved.self, from: fileName(g.id)) {
                wildSightings.merge(saved.wildSightings) { a, _ in a }
                loadedGroups.insert(g.id)
                fetchedAt[g.id] = saved.fetched
            }
        }
    }

    /// Rarity of a species, once its group's counts are downloaded. Species with no wild
    /// sightings at all aren't in iNaturalist's list, so they count as 0.
    func rarity(of species: Species) -> Rarity? {
        guard let g = species.groupID, loadedGroups.contains(g) else { return nil }
        return Rarity(wildSightings: wildSightings[species.id] ?? 0, status: species.status)
    }

    func count(of species: Species) -> Int? {
        guard let g = species.groupID, loadedGroups.contains(g) else { return nil }
        return wildSightings[species.id] ?? 0
    }

    /// Downloads a group's counts if missing or older than 60 days.
    func loadIfNeeded(_ group: SpeciesGroup) async {
        let groupID = group.id
        if let date = fetchedAt[groupID], Date().timeIntervalSince(date) < 60 * 24 * 3600 { return }
        guard !inFlight.contains(groupID) else { return }
        inFlight.insert(groupID)
        defer { inFlight.remove(groupID) }

        struct Response: Decodable {
            struct Result: Decodable {
                struct Taxon: Decodable { let id: Int; let rank: String }
                let count: Int
                let taxon: Taxon
            }
            let results: [Result]
        }
        var counts: [Int: Int] = [:]
        do {
            for page in 1...60 {
                var c = URLComponents(string: "https://api.inaturalist.org/v1/observations/species_counts")!
                c.queryItems = [.init(name: "taxon_id", value: String(groupID)),
                                .init(name: "verifiable", value: "true"),
                                .init(name: "captive", value: "false"),
                                .init(name: "per_page", value: "500"),
                                .init(name: "page", value: String(page))]
                var request = URLRequest(url: c.url!)
                request.setValue(INaturalistClient.userAgent, forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let results = try JSONDecoder().decode(Response.self, from: data).results
                if results.isEmpty { break }
                for r in results where r.taxon.rank == "species" { counts[r.taxon.id] = r.count }
                try await Task.sleep(for: .seconds(1))   // be gentle with iNaturalist
            }
        } catch {
            return   // keep the old counts (if any); try again next time
        }
        wildSightings.merge(counts) { _, new in new }
        loadedGroups.insert(groupID)
        fetchedAt[groupID] = Date()
        Storage.save(Saved(fetched: Date(), wildSightings: counts), to: fileName(groupID))
    }
}
