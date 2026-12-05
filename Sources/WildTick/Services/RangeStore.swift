import Foundation
import MapKit
import AppKit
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

    /// A map region around where the species really lives.
    /// A cell counts if it holds at least 0.2% of all sightings (and at least 3), so one stray
    /// record doesn't zoom out to the world — but a big, less-photographed part of the range
    /// (e.g. the Grey Wolf in Asia) still does. Very widespread species get the whole world.
    var fitRegion: MKCoordinateRegion? {
        guard total > 0 else { return nil }
        let threshold = max(3, Double(total) * 0.002)
        var main = cells.filter { Double($0.count) >= threshold }
        if main.isEmpty { main = cells }   // only a few scattered records: show them all
        guard let first = main.first else { return nil }
        var minLat = first.lat, maxLat = first.lat, minLng = first.lng, maxLng = first.lng
        for c in main {
            minLat = min(minLat, c.lat); maxLat = max(maxLat, c.lat)
            minLng = min(minLng, c.lng); maxLng = max(maxLng, c.lng)
        }
        let pad = 9.0   // each cell is ~11° wide; leave some room around it
        minLat = max(minLat - pad, -75); maxLat = min(maxLat + pad, 80)
        minLng = max(minLng - pad, -180); maxLng = min(maxLng + pad, 180)
        // Spread over most of the globe → just show the world.
        if maxLng - minLng > 220 { return Self.world(minLat: minLat, maxLat: maxLat) }
        return MKCoordinateRegion(
            center: .init(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2),
            span: .init(latitudeDelta: maxLat - minLat, longitudeDelta: maxLng - minLng))
    }

    /// The whole world, keeping the species' north–south extent.
    static func world(minLat: Double = -55, maxLat: Double = 75) -> MKCoordinateRegion {
        MKCoordinateRegion(center: .init(latitude: (minLat + maxLat) / 2, longitude: 10),
                           span: .init(latitudeDelta: max(maxLat - minLat, 60), longitudeDelta: 360))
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

    /// Whether iNaturalist has a "known range" map (drawn by experts, mostly from IUCN) for a species.
    private(set) var hasKnownRange: [Int: Bool] = [:]
    private var knownRangeInFlight: Set<Int> = []
    private let knownRangeFile = "known-ranges.json"

    init() {
        ranges = Storage.load([Int: SpeciesRange].self, from: fileName) ?? [:]
        hasKnownRange = Storage.load([Int: Bool].self, from: knownRangeFile) ?? [:]
    }

    /// Checks once per species: downloads the whole-world range picture (a few KB)
    /// and looks for any coloured pixel. Saved to known-ranges.json.
    func checkKnownRange(_ taxonID: Int) async {
        guard hasKnownRange[taxonID] == nil, !knownRangeInFlight.contains(taxonID) else { return }
        knownRangeInFlight.insert(taxonID)
        defer { knownRangeInFlight.remove(taxonID) }
        var request = URLRequest(url: URL(string: Self.knownRangeTileTemplate(taxonID)
            .replacingOccurrences(of: "{z}/{x}/{y}", with: "0/0/0"))!)
        request.setValue(INaturalistClient.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return }
        hasKnownRange[taxonID] = Self.hasColour(data)
        Storage.save(hasKnownRange, to: knownRangeFile)
    }

    /// True if the PNG has at least one visible pixel (an empty range tile is fully transparent).
    private static func hasColour(_ png: Data) -> Bool {
        guard let rep = NSBitmapImageRep(data: png) else { return false }
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                if let c = rep.colorAt(x: x, y: y), c.alphaComponent > 0.05 { return true }
            }
        }
        return false
    }

    /// iNaturalist's "known range" map tiles: pink shapes of where the species is expected to live.
    nonisolated static func knownRangeTileTemplate(_ taxonID: Int) -> String {
        "https://tiles.inaturalist.org/v1/taxon_ranges/\(taxonID)/{z}/{x}/{y}.png"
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
