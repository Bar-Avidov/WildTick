import Foundation
import MapKit
import Observation

/// Country borders for the "Countries" map on the Progress screen.
/// From Natural Earth (public domain, low-detail "110m" version, ~840 KB):
/// downloaded the first time the map is shown, then read from disk.
@MainActor @Observable
final class CountryShapes {
    struct Country {
        let name: String
        let polygons: [MKPolygon]
    }

    /// Lower-cased name variants ("tanzania", "united republic of tanzania"…) → country.
    private(set) var byName: [String: Country] = [:]
    private(set) var failed = false
    private var loading = false

    private static let url = URL(string: "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_110m_admin_0_countries.geojson")!
    private let fileName = "countries-110m.geojson"

    var isLoaded: Bool { !byName.isEmpty }

    /// The country for a name from Apple Maps ("Tanzania", "United States"…), if known.
    func country(named name: String) -> Country? { byName[Self.key(name)] }

    /// "Côte d’Ivoire" and "Côte d'Ivoire" → the same key.
    private static func key(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "’", with: "'")
    }

    func load() async {
        guard byName.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        failed = false
        let file = Storage.file(fileName)
        var data = try? Data(contentsOf: file)
        if data == nil {
            var request = URLRequest(url: Self.url)
            request.setValue(INaturalistClient.userAgent, forHTTPHeaderField: "User-Agent")
            if let (d, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200 {
                try? d.write(to: file, options: .atomic)
                data = d
            }
        }
        guard let data, let features = try? MKGeoJSONDecoder().decode(data) as? [MKGeoJSONFeature] else {
            failed = true
            return
        }
        var map: [String: Country] = [:]
        var sovereigns: [(String, Country)] = []
        for f in features {
            guard let props = f.properties,
                  let json = try? JSONSerialization.jsonObject(with: props) as? [String: Any] else { continue }
            let polygons = f.geometry.flatMap { shape -> [MKPolygon] in
                if let p = shape as? MKPolygon { return [p] }
                if let m = shape as? MKMultiPolygon { return m.polygons }
                return []
            }
            let names = ["NAME", "NAME_LONG", "ADMIN", "NAME_EN", "FORMAL_EN", "GEOUNIT", "BRK_NAME"]
                .compactMap { json[$0] as? String }
            guard let main = names.first, !polygons.isEmpty else { continue }
            let country = Country(name: main, polygons: polygons)
            for n in names { map[Self.key(n)] = map[Self.key(n)] ?? country }
            // The sovereign state's name only as a last resort: the Falklands list "United Kingdom".
            if let sov = json["SOVEREIGNT"] as? String { sovereigns.append((sov, country)) }
        }
        for (sov, country) in sovereigns where map[Self.key(sov)] == nil { map[Self.key(sov)] = country }
        byName = map
    }
}
