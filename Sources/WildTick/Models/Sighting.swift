import Foundation
import CoreLocation

/// One time you saw an animal. This is *your* data — it lives only on your Mac.
struct Sighting: Codable, Identifiable, Hashable {
    var id = UUID()
    /// Which species (iNaturalist taxon id). Links to `Species.id`.
    var speciesID: Int
    var date: Date
    var latitude: Double
    var longitude: Double
    /// Human-readable place, e.g. "Masai Mara, Kenya".
    var placeName: String
    /// Country name, filled in automatically from the map location.
    var country: String?
    var notes: String = ""

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// A visit = everything you logged at one place on one day (e.g. "Kruger, 12 Aug 2025",
/// 20 species). Not stored separately — worked out from the sightings, so it can never
/// get out of step with them.
struct Visit: Identifiable, Hashable {
    /// "2025-08-12|Kruger National Park"
    let id: String
    let sightings: [Sighting]

    var date: Date { sightings[0].date }
    var placeName: String { sightings[0].placeName }
    var country: String? { sightings.compactMap(\.country).first }
    var coordinate: CLLocationCoordinate2D { sightings[0].coordinate }
    /// Notes shared by the visit (the first non-empty one).
    var notes: String { sightings.map(\.notes).first { !$0.isEmpty } ?? "" }
    var speciesIDs: [Int] { sightings.map(\.speciesID) }

    static func key(for s: Sighting) -> String {
        let day = Calendar.current.dateComponents([.year, .month, .day], from: s.date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0) + "|" + s.placeName
    }
}
