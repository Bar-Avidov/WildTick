import Foundation
import Observation

/// "Often confused with": species that iNaturalist users most often mix up with a given one.
/// Comes from iNaturalist's identifications — e.g. Impala → Grant's Gazelle, Kob, Springbok…
/// Fetched once per species and saved to similar.json.
@MainActor @Observable
final class SimilarStore {
    struct LookAlike: Codable, Hashable {
        let id: Int       // taxon id
        let count: Int    // how many times people confused the two
    }

    private(set) var lookAlikes: [Int: [LookAlike]] = [:]
    private(set) var failed: Set<Int> = []
    private var inFlight: Set<Int> = []
    private let fileName = "similar.json"

    init() {
        lookAlikes = Storage.load([Int: [LookAlike]].self, from: fileName) ?? [:]
    }

    func load(_ taxonID: Int) async {
        guard lookAlikes[taxonID] == nil, !inFlight.contains(taxonID) else { return }
        inFlight.insert(taxonID)
        failed.remove(taxonID)
        defer { inFlight.remove(taxonID) }

        struct Response: Decodable {
            struct Result: Decodable {
                struct Taxon: Decodable { let id: Int; let rank: String? }
                let count: Int
                let taxon: Taxon
            }
            let results: [Result]
        }
        do {
            let url = URL(string: "https://api.inaturalist.org/v1/identifications/similar_species?taxon_id=\(taxonID)&verifiable=true")!
            var request = URLRequest(url: url)
            request.setValue(INaturalistClient.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: request)
            let response = try JSONDecoder().decode(Response.self, from: data)
            lookAlikes[taxonID] = response.results
                .filter { $0.taxon.rank == "species" && $0.taxon.id != taxonID }
                .map { LookAlike(id: $0.taxon.id, count: $0.count) }
            Storage.save(lookAlikes, to: fileName)
        } catch {
            failed.insert(taxonID)
        }
    }
}
