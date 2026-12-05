import Foundation
import MapKit
import Observation

/// Rough continents, worked out from a latitude/longitude.
/// Deliberately simple boxes — good enough to answer "is this African or South American?".
enum Continent: String, Codable, CaseIterable {
    case africa = "Africa"
    case europe = "Europe"
    case asia = "Asia"
    case northAmerica = "North America"
    case centralAmerica = "Central America"
    case southAmerica = "South America"
    case oceania = "Australia & Oceania"
    case antarctica = "Antarctica"

    static func at(lat: Double, lng: Double) -> Continent {
        if lat < -60 { return .antarctica }
        // The Americas
        if lng > -170 && lng < -25 {
            if lat > 23.5 { return .northAmerica }
            if lat > 7 && lng < -60 { return .centralAmerica }   // incl. Mexico's south and the Caribbean
            return .southAmerica
        }
        // Across the date line: Aleutians / Kamchatka in the north, Pacific islands in the south
        if lng <= -170 || lng >= 165 { return lat > 50 ? (lng < 0 ? .northAmerica : .asia) : .oceania }
        // Australia, New Zealand, New Guinea
        if lng >= 110 && lat <= -10 { return .oceania }
        if lng >= 130 && lat < 0 { return .oceania }
        // Europe
        if lat >= 36 && lng >= -25 && lng < 40 { return .europe }
        if lat >= 45 && lng >= 40 && lng < 60 { return .europe }
        // Africa (the Arabian Peninsula and Levant go to Asia)
        if lat < 37.5 && lng >= -25 && lng < 52 {
            return (lng > 35 && lat > 12) ? .asia : .africa
        }
        if lat < 0 && lng < 65 { return .africa }   // Indian Ocean islands like Mauritius
        return .asia
    }
}

/// Where a species has been observed in the wild, as a coarse world grid
/// (cells about 11° wide) with an observation count per cell.
struct SpeciesRange: Codable {
    struct Cell: Codable {
        let lat: Double
        let lng: Double
        let count: Int
    }

    let cells: [Cell]
    let fetched: Date

    var total: Int { cells.reduce(0) { $0 + $1.count } }

    /// e.g. [(Africa, 0.97), (Asia, 0.02)], biggest first, tiny ones (<1%) dropped.
    var continentShares: [(continent: Continent, share: Double)] {
        guard total > 0 else { return [] }
        var counts: [Continent: Int] = [:]
        for c in cells { counts[Continent.at(lat: c.lat, lng: c.lng), default: 0] += c.count }
        return counts
            .map { (continent: $0.key, share: Double($0.value) / Double(total)) }
            .filter { $0.share >= 0.01 }
            .sorted { $0.share > $1.share }
    }

    /// A map region around the cells that hold most observations
    /// (cells with under 1% of sightings are ignored, so one stray record doesn't zoom out to the world).
    var fitRegion: MKCoordinateRegion? {
        guard total > 0 else { return nil }
        let main = cells.filter { Double($0.count) / Double(total) >= 0.01 }
        guard let first = main.first else { return nil }
        var minLat = first.lat, maxLat = first.lat, minLng = first.lng, maxLng = first.lng
        for c in main {
            minLat = min(minLat, c.lat); maxLat = max(maxLat, c.lat)
            minLng = min(minLng, c.lng); maxLng = max(maxLng, c.lng)
        }
        let pad = 9.0   // each cell is ~11° wide; leave some room around it
        minLat = max(minLat - pad, -80); maxLat = min(maxLat + pad, 80)
        minLng = max(minLng - pad, -180); maxLng = min(maxLng + pad, 180)
        return MKCoordinateRegion(
            center: .init(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2),
            span: .init(latitudeDelta: maxLat - minLat, longitudeDelta: maxLng - minLng))
    }
}

/// Fetches and remembers species ranges. One small request per species, ever —
/// results are saved to ranges.json, so reopening a species is instant.
@MainActor @Observable
final class RangeStore {
    private(set) var ranges: [Int: SpeciesRange] = [:]
    private(set) var failed: Set<Int> = []
    private var inFlight: Set<Int> = []
    private let fileName = "ranges.json"

    init() {
        ranges = Storage.load([Int: SpeciesRange].self, from: fileName) ?? [:]
    }

    func load(_ taxonID: Int) async {
        guard ranges[taxonID] == nil, !inFlight.contains(taxonID) else { return }
        inFlight.insert(taxonID)
        failed.remove(taxonID)
        defer { inFlight.remove(taxonID) }
        do {
            ranges[taxonID] = try await Self.fetch(taxonID)
            Storage.save(ranges, to: fileName)
        } catch {
            failed.insert(taxonID)
        }
    }

    /// The whole world at zoom level 0, as grid data. Only verified, wild (non-captive) records.
    private static func fetch(_ taxonID: Int) async throws -> SpeciesRange {
        struct GridResponse: Decodable {
            struct Item: Decodable { let latitude: Double?; let longitude: Double?; let cellCount: Int? }
            let data: [String: Item]?
        }
        let url = URL(string: "https://api.inaturalist.org/v1/grid/0/0/0.grid.json?taxon_id=\(taxonID)&verifiable=true&captive=false")!
        var request = URLRequest(url: url)
        request.setValue(INaturalistClient.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        let grid = try JSONDecoder().decode(GridResponse.self, from: data)
        let cells = (grid.data ?? [:]).values.compactMap { item -> SpeciesRange.Cell? in
            guard let lat = item.latitude, let lng = item.longitude else { return nil }
            return .init(lat: lat, lng: lng, count: item.cellCount ?? 1)
        }
        return SpeciesRange(cells: cells, fetched: Date())
    }

    /// iNaturalist's observation-grid map tiles for a species, in WildTick orange.
    nonisolated static func gridTileTemplate(_ taxonID: Int) -> String {
        "https://api.inaturalist.org/v1/grid/{z}/{x}/{y}.png?taxon_id=\(taxonID)&verifiable=true&captive=false&color=%23e8590c"
    }
}
