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
