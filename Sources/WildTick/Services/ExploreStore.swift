import Foundation
import MapKit
import Observation

/// A place on iNaturalist with an official boundary: a national park, reserve, country…
struct INatPlace: Codable, Hashable, Identifiable {
    let id: Int
    let name: String
    let minLat: Double, maxLat: Double, minLng: Double, maxLng: Double
}

/// What we're exploring: an iNaturalist place, or a circle around a point clicked on the map.
enum ExploreTarget: Hashable {
    case place(INatPlace)
    case point(latitude: Double, longitude: Double, radiusKm: Int, name: String)

    var title: String {
        switch self {
        case .place(let p): p.name
        case .point(_, _, let r, let name): "Within \(r) km of \(name)"
        }
    }

    /// How iNaturalist is asked "only observations in here".
    var queryItems: [URLQueryItem] {
        switch self {
        case .place(let p):
            return [.init(name: "place_id", value: String(p.id))]
        case .point(let lat, let lng, let r, _):
            return [.init(name: "lat", value: String(lat)), .init(name: "lng", value: String(lng)),
                    .init(name: "radius", value: String(r))]
        }
    }

    /// Same, as a URL fragment for map tiles.
    var tileQuery: String {
        queryItems.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
    }

    /// A key for caching results.
    var key: String { tileQuery }

    var region: MKCoordinateRegion {
        switch self {
        case .place(let p):
            let latSpan = max(p.maxLat - p.minLat, 0.05) * 1.15
            let lngSpan = max(p.maxLng - p.minLng, 0.05) * 1.15
            return MKCoordinateRegion(center: .init(latitude: (p.minLat + p.maxLat) / 2, longitude: (p.minLng + p.maxLng) / 2),
                                      span: .init(latitudeDelta: latSpan, longitudeDelta: lngSpan))
        case .point(let lat, let lng, let r, _):
            let meters = Double(r) * 1000 * 2.4
            return MKCoordinateRegion(center: .init(latitude: lat, longitude: lng),
                                      latitudinalMeters: meters, longitudinalMeters: meters)
        }
    }
}

/// One species recorded in the target, with how many times.
struct PlaceSpeciesCount: Hashable {
    let taxonID: Int
    let count: Int
}

/// One observation someone posted on iNaturalist.
struct INatObservation: Identifiable, Hashable {
    let id: Int
    let latitude: Double
    let longitude: Double
    /// True when iNaturalist deliberately blurred the location (up to ~20 km) to protect
    /// a threatened species or the observer's privacy.
    let obscured: Bool
    let date: String?
    let placeGuess: String?
    let observer: String?
    let photoURL: URL?
    let url: URL?

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

/// Talks to iNaturalist for the Explore screen: place search, species per place,
/// and individual observations. Results are kept in memory while the app runs.
@MainActor @Observable
final class ExploreStore {
    private(set) var placeResults: [INatPlace] = []
    /// Same search on Apple Maps — for parks iNaturalist has no boundary for
    /// (e.g. Ramon Crater). Explored as a circle around the point.
    private(set) var appleResults: [Places.Result] = []
    /// True once a search finished with nothing on either side.
    private(set) var noResults = false
    private(set) var speciesCounts: [String: [PlaceSpeciesCount]] = [:]
    private(set) var observations: [String: [INatObservation]] = [:]
    private(set) var observationTotals: [String: Int] = [:]
    private(set) var loading: Set<String> = []
    private(set) var errors: [String: String] = [:]

    private let base = "https://api.inaturalist.org/v1/"

    // MARK: Place search

    func searchPlaces(_ query: String) async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { clearPlaceResults(); return }
        // Ask Apple Maps at the same time as iNaturalist.
        async let apple = Places.search(q)
        struct Response: Decodable {
            struct Result: Decodable {
                struct BBox: Decodable { let coordinates: [[[Double]]] }
                let id: Int
                let displayName: String?
                let name: String
                let boundingBoxGeojson: BBox?
            }
            let results: [Result]
        }
        var inat: [INatPlace] = []
        if let data = try? await get("places/autocomplete", [.init(name: "q", value: q), .init(name: "per_page", value: "12")]),
           let response = try? decoder.decode(Response.self, from: data) {
            inat = response.results.compactMap { r in
                guard let ring = r.boundingBoxGeojson?.coordinates.first, !ring.isEmpty else { return nil }
                let lngs = ring.map { $0[0] }, lats = ring.map { $0[1] }
                return INatPlace(id: r.id, name: r.displayName ?? r.name,
                                 minLat: lats.min()!, maxLat: lats.max()!, minLng: lngs.min()!, maxLng: lngs.max()!)
            }
        }
        placeResults = inat
        appleResults = Array(await apple.prefix(8))
        noResults = placeResults.isEmpty && appleResults.isEmpty
    }

    func clearPlaceResults() { placeResults = []; appleResults = []; noResults = false }

    // MARK: Species in a place

    /// Cache key for a place's species list: place + group (mammals and reptiles are separate lists).
    static func speciesKey(_ target: ExploreTarget, groupID: Int) -> String { "\(target.key)|g\(groupID)" }

    func loadSpecies(in target: ExploreTarget, groupID: Int) async {
        let key = Self.speciesKey(target, groupID: groupID)
        guard speciesCounts[key] == nil, !loading.contains(key) else { return }
        loading.insert(key); errors[key] = nil
        defer { loading.remove(key) }

        struct Response: Decodable {
            struct Result: Decodable {
                struct Taxon: Decodable { let id: Int }
                let count: Int
                let taxon: Taxon
            }
            let totalResults: Int
            let results: [Result]
        }
        var all: [PlaceSpeciesCount] = []
        var page = 1
        do {
            while true {
                let data = try await get("observations/species_counts", target.queryItems + [
                    .init(name: "taxon_id", value: String(groupID)),
                    .init(name: "verifiable", value: "true"),
                    .init(name: "captive", value: "false"),
                    .init(name: "per_page", value: "500"),
                    .init(name: "page", value: String(page)),
                ])
                let r = try decoder.decode(Response.self, from: data)
                all += r.results.map { PlaceSpeciesCount(taxonID: $0.taxon.id, count: $0.count) }
                if all.count >= r.totalResults || r.results.isEmpty || page >= 6 { break }
                page += 1
                try await Task.sleep(for: .seconds(1))
            }
            speciesCounts[key] = all
        } catch {
            errors[key] = "Couldn't load species for this place."
        }
    }

    // MARK: Observations of one species in a place

    static func observationsKey(_ target: ExploreTarget, _ taxonID: Int) -> String { "\(target.key)|\(taxonID)" }

    func loadObservations(of taxonID: Int, in target: ExploreTarget) async {
        let key = Self.observationsKey(target, taxonID)
        guard observations[key] == nil, !loading.contains(key) else { return }
        loading.insert(key); errors[key] = nil
        defer { loading.remove(key) }

        struct Response: Decodable {
            struct Result: Decodable {
                struct User: Decodable { let login: String? }
                struct Photo: Decodable { let url: String? }
                let id: Int
                let location: String?
                let obscured: Bool?
                let observedOn: String?
                let placeGuess: String?
                let uri: String?
                let user: User?
                let photos: [Photo]?
            }
            let totalResults: Int
            let results: [Result]
        }
        do {
            let data = try await get("observations", target.queryItems + [
                .init(name: "taxon_id", value: String(taxonID)),
                .init(name: "verifiable", value: "true"),
                .init(name: "captive", value: "false"),
                .init(name: "order_by", value: "observed_on"),
                .init(name: "order", value: "desc"),
                .init(name: "per_page", value: "50"),
            ])
            let r = try decoder.decode(Response.self, from: data)
            observationTotals[key] = r.totalResults
            observations[key] = r.results.compactMap { o in
                guard let parts = o.location?.split(separator: ","), parts.count == 2,
                      let lat = Double(parts[0]), let lng = Double(parts[1]) else { return nil }
                let photo = o.photos?.first?.url?.replacingOccurrences(of: "/square.", with: "/small.")
                return INatObservation(id: o.id, latitude: lat, longitude: lng, obscured: o.obscured ?? false,
                                       date: o.observedOn, placeGuess: o.placeGuess, observer: o.user?.login,
                                       photoURL: photo.flatMap(URL.init(string:)), url: o.uri.flatMap(URL.init(string:)))
            }
        } catch {
            errors[key] = "Couldn't load sightings."
        }
    }

    // MARK: Helpers

    private var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }

    private func get(_ path: String, _ items: [URLQueryItem]) async throws -> Data {
        var components = URLComponents(string: base + path)!
        components.queryItems = items + [.init(name: "locale", value: "en")]
        var request = URLRequest(url: components.url!)
        request.setValue(INaturalistClient.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// Map tiles showing every observation of a species in the target as a dot.
    nonisolated static func pointsTileTemplate(taxonID: Int, target: ExploreTarget) -> String {
        "https://api.inaturalist.org/v1/points/{z}/{x}/{y}.png?taxon_id=\(taxonID)&\(target.tileQuery)&verifiable=true&captive=false&color=%23e8590c"
    }
}
