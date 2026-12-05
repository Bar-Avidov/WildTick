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
    /// The spot: a short label for exactly where, e.g. "950 m from Grey Refuge Trailhead".
    /// (Older sightings have a full place name here, e.g. "Masai Mara, Kenya".)
    var placeName: String
    /// The park or area the spot is in, e.g. "Parque Nacional Torres del Paine" —
    /// found automatically from the pin. Days in the same area are grouped in the Journal.
    /// nil = not looked up yet; "" = looked up, none found.
    var area: String? = nil
    /// Country name, filled in automatically from the map location.
    var country: String?
    var notes: String = ""

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// The area if known, else the spot label — what sightings are grouped by.
    var areaOrPlace: String { (area?.isEmpty == false ? area : nil) ?? placeName }

    /// "Torres del Paine · 950 m from Grey Refuge Trailhead" (no repeats).
    var displayPlace: String {
        guard let area, !area.isEmpty else { return placeName }
        if placeName.isEmpty || placeName == area || placeName.hasPrefix(area) { return area }
        return "\(area) · \(placeName)"
    }
}

/// A visit = everything you logged in one area (park) on one day (e.g. "Kruger, 12 Aug 2025",
/// 20 species) — possibly at several exact spots. Not stored separately — worked out from the sightings, so it can never
/// get out of step with them.
struct Visit: Identifiable, Hashable {
    /// "2025-08-12|Kruger National Park"
    let id: String
    let sightings: [Sighting]

    var date: Date { sightings[0].date }
    /// The park/area (or the place name, for sightings without one).
    var placeName: String { sightings[0].areaOrPlace }
    var country: String? { sightings.compactMap(\.country).first }
    var coordinate: CLLocationCoordinate2D { sightings[0].coordinate }
    /// Notes shared by the visit (the first non-empty one).
    var notes: String { sightings.map(\.notes).first { !$0.isEmpty } ?? "" }
    var speciesIDs: [Int] { sightings.map(\.speciesID) }
    /// Unique exact spots in this visit (pins), with what was seen at each.
    var spots: [(coordinate: CLLocationCoordinate2D, label: String, sightings: [Sighting])] {
        var out: [(coordinate: CLLocationCoordinate2D, label: String, sightings: [Sighting])] = []
        for s in sightings {
            if let i = out.firstIndex(where: { $0.coordinate.latitude == s.latitude && $0.coordinate.longitude == s.longitude }) {
                out[i].sightings.append(s)
            } else {
                out.append((s.coordinate, s.placeName, [s]))
            }
        }
        return out
    }

    static func key(for s: Sighting) -> String {
        return dayString(s.date) + "|" + s.areaOrPlace
    }

    static func dayString(_ date: Date) -> String {
        let day = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }
}

/// A stay = consecutive days in the same area (e.g. "Torres del Paine, 12–15 Feb, 4 days").
/// Days at most 2 apart count as one stay; a return a year later is a new stay.
struct Stay: Identifiable, Hashable {
    let id: String
    /// Oldest first.
    let visits: [Visit]

    var title: String { visits[0].placeName }
    var country: String? { visits.compactMap(\.country).first }
    var start: Date { visits.first!.date }
    var end: Date { visits.last!.date }
    var days: Int { visits.count }
    var sightings: [Sighting] { visits.flatMap(\.sightings) }
    /// Each species once, in the order first seen.
    var speciesIDs: [Int] {
        var seen = Set<Int>(), out: [Int] = []
        for id in sightings.map(\.speciesID) where seen.insert(id).inserted { out.append(id) }
        return out
    }

    /// Visits (any order) → stays, newest first.
    static func group(_ visits: [Visit]) -> [Stay] {
        let byPlace = Dictionary(grouping: visits, by: \.placeName)
        var stays: [Stay] = []
        for (_, list) in byPlace {
            var run: [Visit] = []
            for v in list.sorted(by: { $0.date < $1.date }) {
                if let last = run.last,
                   Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: last.date),
                                                   to: Calendar.current.startOfDay(for: v.date)).day ?? 99 > 2 {
                    stays.append(Stay(id: "stay|" + run[0].id, visits: run)); run = []
                }
                run.append(v)
            }
            if !run.isEmpty { stays.append(Stay(id: "stay|" + run[0].id, visits: run)) }
        }
        return stays.sorted { $0.end > $1.end }
    }
}
