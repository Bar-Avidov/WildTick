import Foundation
import Observation

/// A trip: a name and a date range, e.g. "South America 2025", 1 Jan – 31 Mar.
/// Sightings aren't assigned to it — everything you logged between those dates is in it.
struct Trip: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var start: Date
    var end: Date
    var notes: String = ""

    /// Whole days: a sighting any time on the last day counts.
    func contains(_ date: Date) -> Bool {
        let cal = Calendar.current
        return cal.startOfDay(for: date) >= cal.startOfDay(for: start)
            && cal.startOfDay(for: date) <= cal.startOfDay(for: end)
    }

    var days: Int {
        (Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: start),
                                         to: Calendar.current.startOfDay(for: end)).day ?? 0) + 1
    }

    var selectionID: String { "trip|\(id.uuidString)" }
}

/// Your trips, saved to trips.json.
@MainActor @Observable
final class TripStore {
    private(set) var trips: [Trip] = []
    private let fileName = "trips.json"

    init() {
        trips = Storage.load([Trip].self, from: fileName) ?? []
    }

    /// Newest first.
    var sorted: [Trip] { trips.sorted { $0.end > $1.end } }

    /// The trip a date falls in (the shortest one, if trips overlap).
    func trip(containing date: Date) -> Trip? {
        trips.filter { $0.contains(date) }.min { $0.days < $1.days }
    }

    func save(_ trip: Trip) {
        if let i = trips.firstIndex(where: { $0.id == trip.id }) { trips[i] = trip } else { trips.append(trip) }
        Storage.save(trips, to: fileName)
    }

    func delete(_ trip: Trip) {
        trips.removeAll { $0.id == trip.id }
        Storage.save(trips, to: fileName)
    }
}
