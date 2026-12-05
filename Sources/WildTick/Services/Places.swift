import Foundation
import MapKit
import CoreLocation

/// Turning place names into map coordinates and back, using Apple Maps.
enum Places {
    struct Result: Identifiable, Hashable {
        let id = UUID()
        let name: String
        let subtitle: String
        let latitude: Double
        let longitude: Double
        var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    }

    /// "Masai Mara" → a list of matching places with coordinates.
    static func search(_ query: String) async -> [Result] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = [.address, .pointOfInterest]
        // Mountains, craters, valleys… (e.g. "Makhtesh Ramon") — macOS 15 and later.
        if #available(macOS 15.0, *) { request.resultTypes.insert(.physicalFeature) }
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        return response.mapItems.map { item in
            let p = item.placemark
            let subtitle = [p.administrativeArea, p.country].compactMap { $0 }.joined(separator: ", ")
            return Result(name: item.name ?? query, subtitle: subtitle,
                          latitude: p.coordinate.latitude, longitude: p.coordinate.longitude)
        }
    }

    /// A clicked map point → ("Kruger National Park, South Africa", "South Africa").
    static func describe(_ coordinate: CLLocationCoordinate2D) async -> (place: String, country: String?) {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let p = try? await CLGeocoder().reverseGeocodeLocation(location).first else {
            return (String(format: "%.4f, %.4f", coordinate.latitude, coordinate.longitude), nil)
        }
        let local = p.areasOfInterest?.first ?? p.locality ?? p.subAdministrativeArea ?? p.administrativeArea
        let place = [local, p.country].compactMap { $0 }.joined(separator: ", ")
        return (place.isEmpty ? (p.ocean ?? "Unknown place") : place, p.country)
    }

    /// What Apple Maps knows about an exact pin.
    struct Spot {
        /// The park / nature reserve it's in, e.g. "Parque Nacional Torres del Paine".
        var area: String?
        /// The nearest town, used when there's no park (e.g. "Mitzpe Ramon").
        var town: String?
        /// A label for the spot itself, e.g. "950 m from Grey Refuge Trailhead"; "" if nothing near.
        var label: String
        var country: String?
    }

    /// A pin → its park, a label for the spot, and the country.
    /// The label uses the nearest named place within 3 km (trailhead, campsite, lodge…),
    /// or the lake it's on, since a field or hill usually has no name.
    static func describeSpot(_ coordinate: CLLocationCoordinate2D) async -> Spot {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let p = try? await CLGeocoder().reverseGeocodeLocation(location).first
        var spot = Spot(area: p?.areasOfInterest?.first(where: isNatureArea),
                        town: p?.locality ?? p?.subAdministrativeArea,
                        label: "", country: p?.country)

        let request = MKLocalPointsOfInterestRequest(center: coordinate, radius: 3000)
        if let items = try? await MKLocalSearch(request: request).start().mapItems,
           let nearest = items
            .compactMap({ item -> (name: String, metres: Double)? in
                guard let name = item.name, name != spot.area else { return nil }
                let c = item.placemark.coordinate
                return (name, location.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)))
            })
            .min(by: { $0.metres < $1.metres }) {
            spot.label = nearest.metres < 150 ? "at \(nearest.name)" : "\(distance(nearest.metres)) from \(nearest.name)"
        } else if let water = p?.inlandWater {
            spot.label = "by \(water)"
        }
        return spot
    }

    /// Apple's "areas of interest" also include malls and office parks ("SkyTown"),
    /// so only names that sound like nature areas count as a park.
    static func isNatureArea(_ name: String) -> Bool {
        let words = ["park", "parque", "parc", "reserve", "reserva", "réserve", "sanctuary", "conservation",
                     "nature", "natural", "wildlife", "game", "forest", "bosque", "wilderness", "refuge",
                     "wetland", "marsh", "delta", "crater", "makhtesh", "mountain", "valley", "canyon",
                     "lake", "lago", "island", "isla", "desert", "glacier", "falls", "gorge", "safari",
                     "ngorongoro", "serengeti", "masai mara", "pantanal", "okavango", "kruger"]
        let notNature = ["industr", "commerce", "business", "office", "technolog", "science park", "car park",
                         "parking", "amusement", "theme park", "water park", "mall", "shopping", "retail", "hotel"]
        let lower = name.lowercased()
        return words.contains { lower.contains($0) } && !notNature.contains { lower.contains($0) }
    }

    /// 940 → "950 m", 2380 → "2.4 km"
    static func distance(_ metres: Double) -> String {
        metres < 1000 ? "\(Int((metres / 50).rounded() * 50)) m"
                      : String(format: "%.1f km", metres / 1000)
    }
}
