import Foundation

/// Talks to the public iNaturalist API (https://api.inaturalist.org/v1/docs/).
/// No account or API key is needed. iNaturalist asks apps to stay around
/// 1 request per second and to identify themselves — we do both.
struct INaturalistClient {
    static let userAgent = "WildTick/0.1 (personal wildlife life-list app for macOS)"
    private let base = URL(string: "https://api.inaturalist.org/v1/")!

    // MARK: - Shapes of the JSON iNaturalist sends back

    struct TaxaResponse: Decodable {
        let totalResults: Int
        let results: [Taxon]
    }

    struct Taxon: Decodable {
        let id: Int
        let name: String
        let rank: String?
        let preferredCommonName: String?
        let ancestorIds: [Int]?
        let observationsCount: Int?
        let wikipediaUrl: String?
        let defaultPhoto: Photo?
        let conservationStatus: Status?
        let extinct: Bool?
    }

    struct Status: Decodable {
        let iucn: Int?
    }

    struct Photo: Decodable {
        let squareUrl: String?
        let mediumUrl: String?
        let attribution: String?
    }

    // MARK: - Requests

    /// One page of taxa. `idAbove` lets us walk through thousands of results
    /// (iNaturalist won't page past 10,000 the normal way — birds have ~11,000).
    func taxa(within groupID: Int, rank: String, idAbove: Int = 0, perPage: Int = 200) async throws -> TaxaResponse {
        var components = URLComponents(url: base.appendingPathComponent("taxa"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            .init(name: "taxon_id", value: String(groupID)),
            .init(name: "rank", value: rank),
            .init(name: "is_active", value: "true"),
            .init(name: "per_page", value: String(perPage)),
            .init(name: "order_by", value: "id"),
            .init(name: "order", value: "asc"),
            .init(name: "id_above", value: String(idAbove)),
            .init(name: "locale", value: "en"),
        ]
        return try await get(components.url!)
    }

    /// Specific taxa by id, e.g. the groups between "Mammals" and each order.
    func taxa(ids: [Int]) async throws -> [Taxon] {
        guard !ids.isEmpty else { return [] }
        let list = ids.map(String.init).joined(separator: ",")
        let url = URL(string: "taxa/\(list)?locale=en", relativeTo: base)!.absoluteURL
        return try await get(url).results
    }

    private func get(_ url: URL) async throws -> TaxaResponse {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(TaxaResponse.self, from: data)
    }

    /// Every taxon of a rank inside a group, e.g. all mammal species.
    /// Calls `progress(done, total)` after each page.
    func allTaxa(within groupID: Int, rank: String,
                 progress: @escaping (Int, Int) -> Void = { _, _ in }) async throws -> [Taxon] {
        var all: [Taxon] = []
        var lastID = 0
        while true {
            let page = try await taxa(within: groupID, rank: rank, idAbove: lastID)
            all += page.results
            progress(all.count, all.count + page.totalResults - page.results.count)
            guard let last = page.results.last, page.results.count == 200 else { break }
            lastID = last.id
            try await Task.sleep(for: .seconds(1))   // be polite to iNaturalist
        }
        return all
    }
}
