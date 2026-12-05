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
}
