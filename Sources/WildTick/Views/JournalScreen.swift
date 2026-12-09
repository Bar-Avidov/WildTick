import SwiftUI
import MapKit

/// Journal: every visit — a park (or place) on a date, with all the species you saw
/// there — newest first. Consecutive days in the same park are grouped into a "stay"
/// (e.g. Torres del Paine, 4 days): open it for all its species and spots on one map,
/// or expand it to see each day. Days can be edited, added to or deleted.
/// Trips (a name + dates, e.g. "South America 2025") sit on top and hold their stays.
struct JournalScreen: View {
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(AppNavigation.self) private var nav
    @Environment(TripStore.self) private var tripStore

    @State private var query = ""
    @State private var editingVisit: Visit?
    @State private var addingVisit = false
    @State private var confirmDelete: Visit?
    /// Stays and trips that are expanded.
    @State private var expanded: Set<String> = []
    @State private var editingTrip: Trip?
    @State private var addingTrip = false
    @State private var confirmDeleteTrip: Trip?

    var body: some View {
        let visits = filtered(sightingStore.visits)
        let stays = Stay.group(visits)
        let selected = visits.first { $0.id == nav.journalSelectedID }
        let selectedStay = stays.first { $0.id == nav.journalSelectedID }
        let selectedTrip = tripStore.trips.first { $0.selectionID == nav.journalSelectedID }

        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    SearchBox(prompt: "Search places, countries, species", text: $query)
                    Menu {
                        Button("New Visit…") { addingVisit = true }
                        Button("New Trip…") { addingTrip = true }
                    } label: { Image(systemName: "plus") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("New visit or trip")
                }
                .padding(10)
                Divider()
                if sightingStore.sightings.isEmpty && tripStore.trips.isEmpty {
                    ContentUnavailableView("No visits yet", systemImage: "book.closed",
                                           description: Text("Click + to log a day out: one place and date, every species you saw."))
                } else {
                    stayList(stays)
                }
            }
            .frame(minWidth: 320, idealWidth: 380, maxWidth: 480)

            Group {
                if let selected {
                    VisitDetail(visit: selected,
                                edit: { editingVisit = selected },
                                delete: { confirmDelete = selected })
                } else if let selectedTrip {
                    TripDetail(trip: selectedTrip,
                               stays: stays.filter { tripStore.trip(containing: $0.start)?.id == selectedTrip.id },
                               openStay: { stay in
                                   expanded.insert(selectedTrip.selectionID)
                                   nav.journalSelectedID = stay.visits.count > 1 ? stay.id : stay.visits[0].id
                               },
                               edit: { editingTrip = selectedTrip },
                               delete: { confirmDeleteTrip = selectedTrip })
                } else if let selectedStay {
                    StayDetail(stay: selectedStay, openDay: { open(day: $0, in: selectedStay) })
                } else {
                    ContentUnavailableView("Choose a visit", systemImage: "book",
                                           description: Text("Pick a day on the left to see and edit it."))
                }
            }
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Journal")
        .onAppear {
            if nav.journalSelectedID == nil, let first = sightingStore.stays.first {
                nav.journalSelectedID = first.visits.count > 1 ? first.id : first.visits[0].id
            }
            reveal(nav.journalSelectedID)
        }
        .onChange(of: nav.journalSelectedID) { _, id in reveal(id) }
        .sheet(item: $editingVisit) { visit in
            LogSightingSheet(editing: visit,
                             species: visit.speciesIDs.compactMap { speciesStore.byID[$0] },
                             onSave: { nav.journalSelectedID = $0 })
        }
        .sheet(item: $editingTrip) { trip in
            TripSheet(trip: trip)
        }
        .sheet(isPresented: $addingTrip) {
            // Start from the stay you're looking at, if any.
            TripSheet(start: selectedStay?.start ?? selected?.date, end: selectedStay?.end ?? selected?.date,
                      onSave: { trip in
                          expanded.insert(trip.selectionID)
                          nav.journalSelectedID = trip.selectionID
                      })
        }
        .confirmationDialog("Delete this trip?", isPresented: Binding(
            get: { confirmDeleteTrip != nil }, set: { if !$0 { confirmDeleteTrip = nil } }),
            presenting: confirmDeleteTrip) { trip in
            Button("Delete Trip", role: .destructive) {
                tripStore.delete(trip)
                nav.journalSelectedID = nil
            }
        } message: { trip in
            Text("“\(trip.name)” is removed from the Journal. Its sightings stay.")
        }
        .sheet(isPresented: $addingVisit) {
            LogSightingSheet(onSave: { nav.journalSelectedID = $0 })
        }
        .confirmationDialog("Delete this visit?", isPresented: Binding(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
            presenting: confirmDelete) { visit in
            Button("Delete \(visit.sightings.count) sighting\(visit.sightings.count == 1 ? "" : "s")", role: .destructive) {
                sightingStore.apply(adding: [], updating: [], deleting: Set(visit.sightings.map(\.id)))
                nav.journalSelectedID = sightingStore.visits.first?.id
            }
        } message: { visit in
            Text("\(visit.placeName), \(visit.date.formatted(date: .long, time: .omitted)). This can't be undone.")
        }
    }

    // MARK: - List

    /// Year sections → trips and stays (newest first). A trip expands into its stays;
    /// a one-day stay is a plain row; a longer one expands into its days.
    private func stayList(_ stays: [Stay]) -> some View {
        @Bindable var nav = nav
        // Each stay goes into the trip its first day falls in, if any.
        var inTrip: [UUID: [Stay]] = [:], loose: [Stay] = []
        for stay in stays {
            if let trip = tripStore.trip(containing: stay.start) { inTrip[trip.id, default: []].append(stay) }
            else { loose.append(stay) }
        }
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        var entries: [JournalEntry] = loose.map { .stay($0) }
        for trip in tripStore.trips where !searching || inTrip[trip.id] != nil || trip.name.localizedCaseInsensitiveContains(query) {
            entries.append(.trip(trip, inTrip[trip.id] ?? []))
        }
        entries.sort { $0.end > $1.end }
        let years = Dictionary(grouping: entries) { Calendar.current.component(.year, from: $0.end) }

        return List(selection: $nav.journalSelectedID) {
            ForEach(years.keys.sorted(by: >), id: \.self) { year in
                Section {
                    ForEach(years[year]!) { entry in
                        switch entry {
                        case .stay(let stay):
                            stayEntry(stay)
                        case .trip(let trip, let tripStays):
                            DisclosureGroup(isExpanded: expansion(trip.selectionID)) {
                                ForEach(tripStays) { stayEntry($0) }
                            } label: {
                                TripRow(trip: trip, stays: tripStays).tag(trip.selectionID)
                                    .contextMenu {
                                        Button("Edit Trip…") { editingTrip = trip }
                                        Button("Delete Trip…", role: .destructive) { confirmDeleteTrip = trip }
                                    }
                            }
                        }
                    }
                } header: {
                    let list = years[year]!.flatMap(\.stays)
                    let days = list.reduce(0) { $0 + $1.days }
                    let sightings = list.reduce(0) { $0 + $1.sightings.count }
                    Text("\(String(year)) · \(days) day\(days == 1 ? "" : "s") · \(sightings) sightings")
                }
            }
        }
        .listStyle(.sidebar)
    }

    @ViewBuilder private func stayEntry(_ stay: Stay) -> some View {
        if stay.visits.count == 1 {
            dayRow(stay.visits[0], inStay: false)
        } else {
            DisclosureGroup(isExpanded: expansion(stay.id)) {
                ForEach(stay.visits) { dayRow($0, inStay: true) }
            } label: {
                StayRow(stay: stay).tag(stay.id)
            }
        }
    }

    /// Open the stay (and trip) holding a visit, so it shows selected in the list —
    /// e.g. after "Open in Journal" on a species page.
    private func reveal(_ id: String?) {
        guard let id, let stay = sightingStore.stays.first(where: { s in s.visits.contains { $0.id == id } }) else { return }
        if stay.visits.count > 1 { expanded.insert(stay.id) }
        if let trip = tripStore.trip(containing: stay.start) { expanded.insert(trip.selectionID) }
    }

    private func expansion(_ id: String) -> Binding<Bool> {
        Binding(get: { expanded.contains(id) },
                set: { if $0 { expanded.insert(id) } else { expanded.remove(id) } })
    }

    private func dayRow(_ visit: Visit, inStay: Bool) -> some View {
        VisitRow(visit: visit, inStay: inStay).tag(visit.id)
            .contextMenu {
                Button("Edit Day…") { editingVisit = visit }
                Button("Delete Day…", role: .destructive) { confirmDelete = visit }
            }
    }

    private func open(day visit: Visit, in stay: Stay) {
        expanded.insert(stay.id)
        nav.journalSelectedID = visit.id
    }

    private func filtered(_ visits: [Visit]) -> [Visit] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return visits }
        return visits.filter { v in
            v.placeName.localizedCaseInsensitiveContains(q)
                || v.sightings.contains { $0.placeName.localizedCaseInsensitiveContains(q) }
                || (v.country?.localizedCaseInsensitiveContains(q) ?? false)
                || v.notes.localizedCaseInsensitiveContains(q)
                || v.speciesIDs.contains { id in
                    guard let s = speciesStore.byID[id] else { return false }
                    return s.displayName.localizedCaseInsensitiveContains(q)
                        || s.scientificName.localizedCaseInsensitiveContains(q)
                }
        }
    }
}

/// A visit in the list: date, place, number of species, a strip of small photos.
struct VisitRow: View {
    let visit: Visit
    /// Inside a stay the park is already in the heading, so show the spots instead.
    var inStay = false
    @Environment(SpeciesStore.self) private var speciesStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(visit.date.formatted(.dateTime.day().month(.abbreviated).weekday(.abbreviated)))
                    .fontWeight(.semibold)
                Spacer()
                Text("\(visit.sightings.count) species").font(.caption).foregroundStyle(.secondary)
            }
            Text(inStay ? spotsText : [visit.placeName, visit.country].compactMap { $0 }.uniqued().joined(separator: " · "))
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 3) {
                ForEach(visit.speciesIDs.prefix(7), id: \.self) { id in
                    SpeciesThumbnail(url: speciesStore.byID[id]?.photoURL(.small), size: 26).photoPreview(speciesStore.byID[id])
                }
                if visit.sightings.count > 7 {
                    Text("+\(visit.sightings.count - 7)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var spotsText: String {
        let labels = visit.spots.map(\.label).filter { !$0.isEmpty && $0 != visit.placeName }
        return labels.isEmpty ? "\(visit.spots.count) spot\(visit.spots.count == 1 ? "" : "s")"
                              : labels.joined(separator: " · ")
    }
}

/// A stay in the list: park, dates, days and species, a strip of small photos.
struct StayRow: View {
    let stay: Stay
    @Environment(SpeciesStore.self) private var speciesStore

    var body: some View {
        let species = stay.speciesIDs
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(stay.title).fontWeight(.semibold).lineLimit(1)
                Spacer()
                Text("\(stay.days) days · \(species.count) species").font(.caption).foregroundStyle(.secondary)
            }
            Text([dateRange(stay.start, stay.end), stay.country].compactMap { $0 }.joined(separator: " · "))
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 3) {
                ForEach(species.prefix(7), id: \.self) { id in
                    SpeciesThumbnail(url: speciesStore.byID[id]?.photoURL(.small), size: 26).photoPreview(speciesStore.byID[id])
                }
                if species.count > 7 {
                    Text("+\(species.count - 7)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// "12–15 Feb 2025", or "30 Jan – 2 Feb 2025".
func dateRange(_ start: Date, _ end: Date) -> String {
    let cal = Calendar.current
    if cal.isDate(start, inSameDayAs: end) { return end.formatted(.dateTime.day().month(.abbreviated).year()) }
    if cal.isDate(start, equalTo: end, toGranularity: .month) {
        return "\(start.formatted(.dateTime.day()))–\(end.formatted(.dateTime.day().month(.abbreviated).year()))"
    }
    return "\(start.formatted(.dateTime.day().month(.abbreviated))) – \(end.formatted(.dateTime.day().month(.abbreviated).year()))"
}

/// A stay on the right: the park, its dates, one map with every spot, all species
/// (with how many days you saw each), and the days to open.
struct StayDetail: View {
    let stay: Stay
    let openDay: (Visit) -> Void
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(AppNavigation.self) private var nav

    var body: some View {
        let sightings = stay.sightings
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(stay.title).font(.title.bold())
                    Label([dateRange(stay.start, stay.end), "\(stay.days) days", stay.country].compactMap { $0 }.joined(separator: " · "),
                          systemImage: "calendar")
                        .foregroundStyle(.secondary)
                }

                SpotsMap(sightings: sightings)
                    .frame(maxWidth: 640, minHeight: 300, maxHeight: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .id(stay.id + "|\(sightings.count)")
                Text("Each pin is a spot where you saw something. Hover a pin for what and when.")
                    .font(.caption).foregroundStyle(.secondary)

                Text("\(stay.speciesIDs.count) species").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], alignment: .leading, spacing: 14) {
                    ForEach(stay.speciesIDs, id: \.self) { id in
                        if let species = speciesStore.byID[id] {
                            let days = Set(sightings.filter { $0.speciesID == id }.map { Visit.dayString($0.date) }).count
                            Button {
                                nav.cameFromExplore = false
                                nav.show(species: id)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    PhotoFrame(url: species.photoURL(.small), width: 140, height: 105, cornerRadius: 8)
                                    Text(species.displayName).font(.callout.weight(.semibold)).lineLimit(1)
                                    Text(days > 1 ? "seen on \(days) days" : species.scientificName)
                                        .font(.caption).italic(days <= 1).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .frame(width: 140, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Open \(species.displayName)")
                        }
                    }
                }

                Text("Days").font(.headline)
                ForEach(stay.visits) { visit in
                    Button { openDay(visit) } label: {
                        HStack {
                            Text(visit.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                .fontWeight(.medium).frame(width: 110, alignment: .leading)
                            Text(visit.speciesIDs.compactMap { speciesStore.byID[$0]?.displayName }.joined(separator: ", "))
                                .foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: 640)
                }
            }
            .padding(20)
        }
    }
}

/// A satellite map with a pin for every exact spot, zoomed to fit them all.
/// Each pin is labelled with what you saw there (and when, if over several days).
struct SpotsMap: View {
    let sightings: [Sighting]
    @Environment(SpeciesStore.self) private var speciesStore

    var body: some View {
        let spots = Dictionary(grouping: sightings) { "\($0.latitude),\($0.longitude)" }.values.map { $0 }
        let multiDay = Set(sightings.map { Visit.dayString($0.date) }).count > 1
        Map(initialPosition: .region(Self.fit(sightings.map(\.coordinate)))) {
            ForEach(spots, id: \.first!.id) { group in
                let names = group.compactMap { speciesStore.byID[$0.speciesID]?.displayName }.joined(separator: ", ")
                let when = multiDay ? " · " + group[0].date.formatted(.dateTime.day().month(.abbreviated)) : ""
                Marker(names + when, systemImage: "pawprint.fill", coordinate: group[0].coordinate).tint(.red)
            }
        }
        .mapStyle(.hybrid(elevation: .realistic))
        .mapControls { MapZoomStepper(); MapCompass() }
    }

    /// A region that shows every coordinate with some margin (at least ~2 km across).
    static func fit(_ coords: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coords.first else {
            return MKCoordinateRegion(center: .init(latitude: 0, longitude: 0), span: .init(latitudeDelta: 100, longitudeDelta: 100))
        }
        var minLat = first.latitude, maxLat = first.latitude, minLng = first.longitude, maxLng = first.longitude
        for c in coords {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLng = min(minLng, c.longitude); maxLng = max(maxLng, c.longitude)
        }
        return MKCoordinateRegion(
            center: .init(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2),
            span: .init(latitudeDelta: max((maxLat - minLat) * 1.4, 0.02),
                        longitudeDelta: max((maxLng - minLng) * 1.4, 0.02)))
    }
}

/// One visit, on the right: header with Edit / Delete, a small map, notes,
/// and every species as a photo card (click to open its page).
struct VisitDetail: View {
    let visit: Visit
    let edit: () -> Void
    let delete: () -> Void
    @Environment(SpeciesStore.self) private var speciesStore
    @State private var changingSighting: Sighting?
    @State private var confirmRemove: Sighting?
    @Environment(SightingStore.self) private var sightingStore
    @Environment(AppNavigation.self) private var nav

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(visit.date.formatted(date: .complete, time: .omitted)).font(.title.bold())
                        Label([visit.placeName, visit.country].compactMap { $0 }.uniqued().joined(separator: " · "),
                              systemImage: "mappin.and.ellipse")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: edit) { Label("Edit / Add Species", systemImage: "square.and.pencil") }
                        .buttonStyle(.borderedProminent)
                        .help("Change the date, place or notes, add species or remove some")
                    Button(role: .destructive, action: delete) { Image(systemName: "trash") }
                        .help("Delete this visit")
                }

                SpotsMap(sightings: visit.sightings)
                    .frame(maxWidth: 640, minHeight: 260, maxHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .id(visit.id + "|\(visit.sightings.map(\.latitude).reduce(0, +))")

                if !visit.notes.isEmpty {
                    Text(visit.notes)
                        .padding(10)
                        .frame(maxWidth: 560, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }

                Text("\(visit.sightings.count) species").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], alignment: .leading, spacing: 14) {
                    ForEach(visit.sightings) { sighting in
                        if let species = speciesStore.byID[sighting.speciesID] {
                            card(species, sighting: sighting)
                        }
                    }
                }
            }
            .padding(20)
        }
        .sheet(item: $changingSighting) { ChangeSpeciesSheet(sighting: $0) }
        .confirmationDialog("Delete this sighting?", isPresented: Binding(
            get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } }),
            presenting: confirmRemove) { sighting in
            Button("Delete", role: .destructive) { sightingStore.delete(sighting) }
        } message: { sighting in
            Text("\(speciesStore.byID[sighting.speciesID]?.displayName ?? "This species") is removed from this day. The other species stay. This can't be undone.")
        }
    }

    private func card(_ species: Species, sighting: Sighting) -> some View {
        ZStack(alignment: .topTrailing) {
            cardButton(species, sighting: sighting)
            Menu {
                Button("Open Species Page") { nav.cameFromExplore = false; nav.show(species: species.id) }
                Button("Change Species…") { changingSighting = sighting }
                Divider()
                Button("Delete Sighting…", role: .destructive) { confirmRemove = sighting }
            } label: {
                Image(systemName: "ellipsis.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.55))
                    .font(.title3)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(4)
            .help("Change species or delete")
        }
    }

    private func cardButton(_ species: Species, sighting: Sighting) -> some View {
        Button {
            nav.cameFromExplore = false
            nav.show(species: species.id)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                PhotoFrame(url: species.photoURL(.small), width: 140, height: 105, cornerRadius: 8)
                Text(species.displayName).font(.callout.weight(.semibold)).lineLimit(1)
                Text(sighting.placeName != visit.placeName && !sighting.placeName.isEmpty
                     ? sighting.placeName : species.scientificName)
                    .font(.caption).italic(sighting.placeName == visit.placeName || sighting.placeName.isEmpty)
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 140, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(species.displayName)")
        .contextMenu {
            Button("Open Species Page") { nav.cameFromExplore = false; nav.show(species: species.id) }
            Button("Change Species…") { changingSighting = sighting }
            Button("Delete Sighting…", role: .destructive) { confirmRemove = sighting }
        }
    }
}

private extension Array where Element == String {
    /// ["Kenya", "Kenya"] → ["Kenya"] (place names often already end with the country).
    func uniqued() -> [String] {
        var out: [String] = []
        for s in self where !out.contains(where: { $0 == s || $0.hasSuffix(", " + s) || s.isEmpty }) { out.append(s) }
        return out
    }
}

/// A row of the Journal list: a trip (holding stays) or a stay on its own.
enum JournalEntry: Identifiable {
    case trip(Trip, [Stay])
    case stay(Stay)

    var id: String {
        switch self {
        case .trip(let t, _): t.selectionID
        case .stay(let s): s.id
        }
    }
    var end: Date {
        switch self {
        case .trip(let t, _): t.end
        case .stay(let s): s.end
        }
    }
    var stays: [Stay] {
        switch self {
        case .trip(_, let s): s
        case .stay(let s): [s]
        }
    }
}

/// A trip in the list: name, dates, parks, species.
struct TripRow: View {
    let trip: Trip
    let stays: [Stay]

    var body: some View {
        let species = Set(stays.flatMap(\.speciesIDs)).count
        let countries = Array(Set(stays.compactMap(\.country))).sorted()
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Label(trip.name, systemImage: "airplane").fontWeight(.bold).lineLimit(1)
                Spacer()
                Text("\(species) species").font(.caption).foregroundStyle(.secondary)
            }
            Text("\(dateRange(trip.start, trip.end)) · \(trip.days) days · \(stays.count) place\(stays.count == 1 ? "" : "s")")
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            if !countries.isEmpty {
                Text(countries.joined(separator: " · ")).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
}

/// A trip on the right: dates and numbers, one map with every spot, every species
/// (new-for-you ones marked), and its parks and places to open.
struct TripDetail: View {
    let trip: Trip
    let stays: [Stay]
    let openStay: (Stay) -> Void
    let edit: () -> Void
    let delete: () -> Void
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(AppNavigation.self) private var nav

    var body: some View {
        let sightings = stays.flatMap(\.sightings)
        let speciesIDs = Array(Set(sightings.map(\.speciesID)))
            .sorted { (speciesStore.byID[$0]?.displayName ?? "") < (speciesStore.byID[$1]?.displayName ?? "") }
        let lifers = liferIDs(in: sightings)
        let countries = Array(Set(sightings.compactMap(\.country))).sorted()

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(trip.name, systemImage: "airplane").font(.title.bold())
                        Text("\(dateRange(trip.start, trip.end)) · \(trip.days) days")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: edit) { Label("Edit Trip", systemImage: "square.and.pencil") }
                    Button(role: .destructive, action: delete) { Image(systemName: "trash") }
                        .help("Delete the trip (its sightings stay)")
                }

                HStack(spacing: 12) {
                    StatTile(value: speciesIDs.count, label: "Species", symbol: "binoculars")
                    StatTile(value: lifers.count, label: "New for you", symbol: "sparkle")
                    StatTile(value: stays.count, label: "Places", symbol: "mappin.and.ellipse")
                    StatTile(value: countries.count, label: "Countries", symbol: "globe.americas")
                }

                if !trip.notes.isEmpty {
                    Text(trip.notes).padding(10).frame(maxWidth: 640, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                }

                if sightings.isEmpty {
                    ContentUnavailableView("Nothing logged on these dates yet", systemImage: "calendar",
                                           description: Text("Sightings you log between \(dateRange(trip.start, trip.end)) appear here."))
                } else {
                    SpotsMap(sightings: sightings)
                        .frame(maxWidth: 760, minHeight: 340, maxHeight: 340)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .id(trip.selectionID + "|\(sightings.count)")

                    Text("Places").font(.headline)
                    ForEach(stays.sorted { $0.start < $1.start }) { stay in
                        Button { openStay(stay) } label: {
                            HStack {
                                Text(dateRange(stay.start, stay.end)).fontWeight(.medium).frame(width: 130, alignment: .leading)
                                Text(stay.title).lineLimit(1)
                                Spacer()
                                Text("\(stay.speciesIDs.count) species").foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: 760)
                    }

                    Text("\(speciesIDs.count) species · \(lifers.count) new for you").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], alignment: .leading, spacing: 14) {
                        ForEach(speciesIDs, id: \.self) { id in
                            if let species = speciesStore.byID[id] {
                                Button {
                                    nav.cameFromExplore = false
                                    nav.show(species: id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        ZStack(alignment: .topLeading) {
                                            PhotoFrame(url: species.photoURL(.small), width: 140, height: 105, cornerRadius: 8)
                                            if lifers.contains(id) {
                                                Text("NEW").font(.caption2.weight(.heavy)).foregroundStyle(.white)
                                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                                    .background(Color.orange, in: Capsule()).padding(5)
                                            }
                                        }
                                        HStack(spacing: 4) {
                                            if let g = species.groupID.flatMap(SpeciesGroup.with(id:)) {
                                                Image(systemName: g.symbol).font(.caption).foregroundStyle(.secondary)
                                            }
                                            Text(species.displayName).font(.callout.weight(.semibold)).lineLimit(1)
                                        }
                                        Text(species.scientificName).font(.caption).italic().foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    .frame(width: 140, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("Open \(species.displayName)")
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    /// Species whose first-ever sighting (by you) was on this trip.
    private func liferIDs(in tripSightings: [Sighting]) -> Set<Int> {
        var first: [Int: Date] = [:]
        for s in sightingStore.sightings where first[s.speciesID].map({ s.date < $0 }) ?? true {
            first[s.speciesID] = s.date
        }
        return Set(Set(tripSightings.map(\.speciesID)).filter { id in first[id].map(trip.contains) ?? false })
    }
}
