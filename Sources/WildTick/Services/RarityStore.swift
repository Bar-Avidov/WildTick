import Foundation
import Observation

/// Wild sightings per species, for the rarity score (see Rarity.swift).
/// One download for the whole group — about 10 requests, one per second, ~200 KB —
/// saved to rarity-<group>.json and refreshed every 60 days.
@MainActor @Observable
final class RarityStore {
    private struct Saved: Codable {
        let fetched: Date
        let wildSightings: [Int: Int]
    }

    private(set) var wildSightings: [Int: Int] = [:]
    private(set) var isLoaded = false
    private(set) var isLoading = false
    private let groupID: Int
    private var fileName: String { "rarity-\(groupID).json" }

    init(groupID: Int) {
        self.groupID = groupID
        if let saved = Storage.load(Saved.self, from: fileName) {
            wildSightings = saved.wildSightings
            isLoaded = true
            needsRefresh = Date().timeIntervalSince(saved.fetched) > 60 * 24 * 3600
        }
    }
    private var needsRefresh = true

    /// Rarity of a species, once the counts are downloaded. Species with no wild
    /// sightings at all aren't in iNaturalist's list, so they count as 0.
    func rarity(of species: Species) -> Rarity? {
        guard isLoaded else { return nil }
        return Rarity(wildSightings: wildSightings[species.id] ?? 0, status: species.status)
    }

    func count(of species: Species) -> Int? {
        isLoaded ? wildSightings[species.id] ?? 0 : nil
    }

    func loadIfNeeded() async {
        guard needsRefresh, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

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
            for page in 1...40 {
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
            return   // keep the old counts (if any); try again next launch
        }
        wildSightings = counts
        isLoaded = true
        needsRefresh = false
        Storage.save(Saved(fetched: Date(), wildSightings: counts), to: fileName)
    }
}
