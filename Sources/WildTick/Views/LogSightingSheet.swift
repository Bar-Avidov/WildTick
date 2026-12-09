import SwiftUI
import MapKit

/// The "I saw it!" form — for one species or a whole day out.
/// Pick the date and place once, then tick every species you saw there:
/// iNaturalist's list of species recorded around that spot is shown to tick from,
/// and you can add any other species by name. Saving makes one sighting per species,
/// all with the same date, place and notes.
///
/// Opens with a species already chosen (species page), a location (big map),
/// a park (Explore → "I was here"), or an existing visit to edit (Journal).
struct LogSightingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(ExploreStore.self) private var exploreStore
    @Environment(RarityStore.self) private var rarityStore

    /// Species ticked so far, in the order they were added.
    @State private var chosen: [Species]
    @State private var speciesQuery = ""
    @State private var date = Date()
    @State private var coordinate: CLLocationCoordinate2D?
    /// Label for the exact spot, e.g. "950 m from Grey Refuge Trailhead" (filled in from the pin).
    @State private var placeName = ""
    /// The park / area, e.g. "Parque Nacional Torres del Paine" (filled in from the pin).
    @State private var area = ""
    @State private var country: String?
    /// Typed by hand → no longer overwritten when the pin moves.
    @State private var areaEdited = false
    @State private var labelEdited = false
    /// Editing a visit: pins stay where they are unless you click the map.
    @State private var locationChanged = false
    @State private var lookingUp = false
    @State private var notes = ""
    @State private var placeQuery = ""
    @State private var placeResults: [Places.Result] = []
    @State private var camera: MapCameraPosition
    /// Where the "recorded here" suggestions come from: the park itself (from Explore),
    /// or a 15 km circle around the pin.
    @State private var park: ExploreTarget?
    @State private var showAllSuggestions = false
    /// Which group "Recorded here" lists — starts as the toolbar's group, switchable in the form.
    @State private var suggestGroup: SpeciesGroup?
    @FocusState private var searchFocused: Bool
    /// Set when editing a visit from the Journal: its sightings are updated, not duplicated.
    private var editing: Visit?
    /// Called after saving with the visit's id, so the Journal can keep it selected.
    private var onSave: ((String) -> Void)?

    /// Edit a visit: date, place, notes and which species — all at once.
    init(editing visit: Visit, species: [Species], onSave: ((String) -> Void)? = nil) {
        self.init()
        editing = visit
        self.onSave = onSave
        _chosen = State(initialValue: species)
        _date = State(initialValue: visit.date)
        _coordinate = State(initialValue: visit.coordinate)
        _placeName = State(initialValue: visit.spots.count == 1 ? visit.sightings[0].placeName : "")
        _area = State(initialValue: visit.sightings[0].area ?? "")
        _areaEdited = State(initialValue: true)
        _labelEdited = State(initialValue: true)
        _country = State(initialValue: visit.country)
        _notes = State(initialValue: visit.notes)
        _camera = State(initialValue: .region(MKCoordinateRegion(center: visit.coordinate,
                                                                 span: .init(latitudeDelta: 1.5, longitudeDelta: 1.5))))
    }

    init(species: Species? = nil, coordinate: CLLocationCoordinate2D? = nil, park: ExploreTarget? = nil,
         onSave: ((String) -> Void)? = nil) {
        self.onSave = onSave
        _chosen = State(initialValue: species.map { [$0] } ?? [])
        _park = State(initialValue: park)
        let start = coordinate ?? park?.region.center
        _coordinate = State(initialValue: start)
        _camera = State(initialValue: park.map { .region($0.region) }
            ?? start.map { .region(MKCoordinateRegion(center: $0, span: .init(latitudeDelta: 3, longitudeDelta: 3))) }
            ?? .automatic)
    }

    private var suggestionTarget: ExploreTarget? {
        if let park { return park }
        guard let c = coordinate else { return nil }
        // Rounded so small pin moves reuse the same list.
        let lat = (c.latitude * 20).rounded() / 20, lng = (c.longitude * 20).rounded() / 20
        return .point(latitude: lat, longitude: lng, radiusKm: 15, name: placeName)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(editing != nil ? "Edit visit" : chosen.count > 1 ? "Log \(chosen.count) sightings" : "Log a sighting")
                .font(.title2.bold()).padding(.top, 16)

            Form {
                Section("When") {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                }
                whereSection
                addSpeciesSection
                chosenSection
                suggestionsSection
                Section("Notes (saved with every species)") {
                    TextEditor(text: $notes)
                        .frame(minHeight: 50)
                        .font(.body)
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if chosen.isEmpty || coordinate == nil {
                    Text(coordinate == nil ? "Set a location on the map" : "Tick at least one species")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button(editing != nil ? "Save Changes" : chosen.count > 1 ? "Save \(chosen.count) Sightings" : "Save Sighting", action: save)
                    .keyboardShortcut(.return, modifiers: .command)   // plain Return adds a species
                    .buttonStyle(.borderedProminent)
                    .help("Save (⌘Return)")
                    .disabled(chosen.isEmpty || coordinate == nil)
            }
            .padding(16)
        }
        .fitAboveDock(width: 640, idealHeight: 860)
        .onAppear {
            if editing != nil { return }
            if let coordinate {
                describe(coordinate)   // park + spot label for the starting pin
            } else if let last = sightingStore.sightings.last {
                // Day 2 of a trip: open zoomed in where you logged last, ready for the next spot.
                camera = .region(MKCoordinateRegion(center: last.coordinate,
                                                    span: .init(latitudeDelta: 0.25, longitudeDelta: 0.25)))
            }
        }
        // Key ignores the place name, so typing it doesn't reload.
        .task(id: "\(suggestionTarget?.key ?? "")|\(currentSuggestGroup.id)") {
            if let target = suggestionTarget, speciesStore.isLoaded(currentSuggestGroup) {
                showAllSuggestions = false
                await exploreStore.loadSpecies(in: target, groupID: currentSuggestGroup.id)
            }
        }
    }

    // MARK: - Where

    @ViewBuilder private var whereSection: some View {
        Section("Where") {
            if let park {
                HStack {
                    Label(park.title, systemImage: "mappin.and.ellipse").fontWeight(.medium)
                    Spacer()
                    Button("Change") { self.park = nil }
                        .help("Pick another place or pin")
                }
            } else {
                HStack {
                    SearchBox(prompt: "Search a place, e.g. Masai Mara", text: $placeQuery, onSubmit: searchPlaces)
                    Button("Search", action: searchPlaces)
                }
                ForEach(placeResults.prefix(5)) { r in
                    Button {
                        placeResults = []
                        setLocation(r.coordinate)
                        camera = .region(MKCoordinateRegion(center: r.coordinate,
                                                            span: .init(latitudeDelta: 0.3, longitudeDelta: 0.3)))
                    } label: {
                        VStack(alignment: .leading) {
                            Text(r.name)
                            Text(r.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            MapReader { proxy in
                Map(position: $camera) {
                    // Your earlier spots (blue dots), so a second day at the same place gets the same pin.
                    ForEach(earlierSpots) { spot in
                        Annotation("", coordinate: spot.coordinate, anchor: .center) {
                            Circle().fill(Color.blue).frame(width: 12, height: 12)
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                .shadow(radius: 1)
                                .help("\(spot.title) · \(spot.subtitle)")
                        }
                    }
                    if let editing, !locationChanged {
                        // Editing: every species keeps its own pin.
                        ForEach(Array(editing.spots.enumerated()), id: \.offset) { _, spot in
                            Marker(spot.label.isEmpty ? "Sighting" : spot.label, systemImage: "pawprint.fill",
                                   coordinate: spot.coordinate)
                                .tint(.red)
                        }
                    } else if let coordinate {
                        Marker(chosen.count == 1 ? chosen[0].displayName : "Sightings", systemImage: "pawprint.fill",
                               coordinate: coordinate)
                            .tint(.red)
                    }
                }
                .mapStyle(.hybrid(elevation: .realistic))
                .mapControls { MapZoomStepper(); MapCompass() }
                .onTapGesture { point in
                    // A click on (or right next to) a blue dot reuses that exact spot.
                    if let spot = earlierSpots.first(where: { spot in
                        guard let p = proxy.convert(spot.coordinate, to: .local) else { return false }
                        return hypot(p.x - point.x, p.y - point.y) <= 10
                    }) {
                        use(spot)
                    } else if let c = proxy.convert(point, from: .local) {
                        setLocation(c)
                    }
                }
            }
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Text(editing != nil && !locationChanged && (editing?.spots.count ?? 0) > 1
                 ? "Each species keeps its own pin. Click the map only to move all of them to one spot."
                 : "Zoom in and click the exact spot — the field, the hill. The park is found automatically."
                   + (earlierSpots.isEmpty ? "" : " Blue dots are spots you used before: click one to use the exact same place."))
                .font(.caption).foregroundStyle(.secondary)

            if let near = nearestEarlierSpot {
                HStack(spacing: 8) {
                    Image(systemName: "mappin.circle.fill").foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(Places.distance(near.metres)) from your spot “\(near.spot.title)”").font(.callout)
                        Text(near.spot.subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Use that spot") { use(near.spot) }
                }
            }

            HStack {
                TextField("Park / area", text: Binding(get: { area }, set: { area = $0; areaEdited = true }),
                          prompt: Text("Found from the pin, e.g. Torres del Paine"))
                if lookingUp { ProgressView().controlSize(.small) }
            }
            TextField("Spot", text: Binding(get: { placeName }, set: { placeName = $0; labelEdited = true }),
                      prompt: Text(editing != nil && !locationChanged && (editing?.spots.count ?? 0) > 1
                                   ? "Several spots — kept as they are" : "Optional, e.g. hill above the lake"))
                .disabled(editing != nil && !locationChanged && (editing?.spots.count ?? 0) > 1)
        }
    }

    // MARK: - Add a species by name

    /// The search box and its results live in ONE form row. (As separate rows, every letter
    /// typed added/removed rows, which threw the cursor out of the box.)
    @ViewBuilder private var addSpeciesSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                SearchBox(prompt: "Type a name, e.g. Leopard or Panthera pardus", text: $speciesQuery,
                          focus: $searchFocused,
                          onSubmit: { if let first = speciesResults.first { add(first) } })

                ForEach(speciesResults) { s in
                    Button { add(s) } label: {
                        HStack {
                            SpeciesThumbnail(url: s.photoURL(.small), size: 28).photoPreview(s)
                            Text(s.displayName)
                            Text(s.scientificName).italic().foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            if isChosen(s) {
                                Image(systemName: "checkmark").foregroundStyle(.green)
                            } else {
                                Image(systemName: "plus.circle").foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if !speciesQuery.isEmpty && speciesResults.isEmpty {
                    Text("No species called “\(speciesQuery)”").font(.callout).foregroundStyle(.secondary)
                }
            }
        } header: {
            Label("Add a species by name", systemImage: "plus.magnifyingglass")
        } footer: {
            Text("Press Return to add the top result. Or tick species from the list below.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var speciesResults: [Species] {
        speciesQuery.trimmingCharacters(in: .whitespaces).isEmpty ? [] : speciesStore.searchAll(speciesQuery, limit: 6)
    }

    private func add(_ s: Species) {
        if !isChosen(s) { chosen.append(s) }
        speciesQuery = ""
        searchFocused = true   // ready for the next name
    }

    // MARK: - Your list

    @ViewBuilder private var chosenSection: some View {
        if !chosen.isEmpty {
            Section {
                ForEach(chosen) { s in
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        SpeciesThumbnail(url: s.photoURL(.small), size: 32).photoPreview(s)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(s.displayName).fontWeight(.semibold)
                            Text(s.scientificName).font(.caption).italic().foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { toggle(s) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                    }
                }
            } header: {
                Text("Your list (\(chosen.count))")
            }
        }
    }

    // MARK: - Recorded here (tick to add)

    private var currentSuggestGroup: SpeciesGroup { suggestGroup ?? speciesStore.group }

    @ViewBuilder private var suggestionsSection: some View {
        let title = park.map { "Recorded in \($0.title)" } ?? "Recorded within 15 km on iNaturalist"
        Section {
            Picker("Group", selection: Binding(get: { currentSuggestGroup }, set: { suggestGroup = $0 })) {
                ForEach(SpeciesGroup.all) { g in
                    Label(g.name, systemImage: g.symbol).tag(g)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if !speciesStore.isLoaded(currentSuggestGroup) {
                Text("\(currentSuggestGroup.name) aren't downloaded yet — pick them once in the toolbar switch, then they show here.")
                    .foregroundStyle(.secondary)
            } else if let target = suggestionTarget {
                let key = ExploreStore.speciesKey(target, groupID: currentSuggestGroup.id)
                let seen = sightingStore.seenSpeciesIDs
                let all = (exploreStore.speciesCounts[key] ?? [])
                    .compactMap { c in speciesStore.byID[c.taxonID].map { (species: $0, count: c.count) } }
                let shown = showAllSuggestions ? all : Array(all.prefix(30))

                if exploreStore.loading.contains(key) {
                    HStack { ProgressView().controlSize(.small); Text("Asking iNaturalist…").foregroundStyle(.secondary) }
                } else if let error = exploreStore.errors[key] {
                    Text(error).foregroundStyle(.secondary)
                } else if all.isEmpty {
                    Text("No \(currentSuggestGroup.name.lowercased()) recorded here on iNaturalist — add species by name above.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(shown, id: \.species.id) { item in
                        suggestionRow(item.species, count: item.count, everSeen: seen.contains(item.species.id))
                    }
                    if all.count > shown.count {
                        Button("Show all \(all.count) species") { showAllSuggestions = true }
                            .buttonStyle(.link)
                    }
                }
            } else {
                Text("Set the location first — then every \(currentSuggestGroup.name.lowercased().dropLast()) recorded there appears here to tick.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(title)
        } footer: {
            Text("Most observed first. Tick everything you saw that day.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func suggestionRow(_ s: Species, count: Int, everSeen: Bool) -> some View {
        Button { toggle(s) } label: {
            HStack(spacing: 10) {
                Image(systemName: isChosen(s) ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(isChosen(s) ? Color.green : .secondary)
                SpeciesThumbnail(url: s.photoURL(.small), size: 30).photoPreview(s)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 5) {
                        Text(s.displayName).fontWeight(isChosen(s) ? .semibold : .regular)
                        if let rarity = rarityStore.rarity(of: s) { RarityBadge(rarity: rarity) }
                    }
                    Text(s.scientificName).font(.caption).italic().foregroundStyle(.secondary)
                }
                Spacer()
                if !everSeen {
                    Image(systemName: "sparkle").foregroundStyle(.orange).help("New for you")
                }
                Text("\(count.formatted()) obs").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private func isChosen(_ s: Species) -> Bool { chosen.contains { $0.id == s.id } }

    private func toggle(_ s: Species) {
        if let i = chosen.firstIndex(where: { $0.id == s.id }) { chosen.remove(at: i) } else { chosen.append(s) }
    }

    private func searchPlaces() {
        let q = placeQuery
        guard !q.isEmpty else { return }
        Task { placeResults = await Places.search(q) }
    }

    // MARK: - Earlier spots

    /// A place you logged sightings at before (one per exact pin), to reuse.
    struct EarlierSpot: Identifiable {
        let id: String
        let coordinate: CLLocationCoordinate2D
        let label: String
        let area: String
        let country: String?
        let dates: [Date]
        let species: Int

        var title: String { label.isEmpty ? (area.isEmpty ? "Unnamed spot" : area) : label }
        var subtitle: String {
            let days = dates.count == 1 ? dates[0].formatted(date: .abbreviated, time: .omitted)
                : "\(dates.count) days, last \(dates.max()!.formatted(date: .abbreviated, time: .omitted))"
            let place = area.isEmpty || area == label ? "" : "\(area) · "
            return "\(place)\(days) · \(species) species"
        }
    }

    /// Every distinct pin you've used (all groups), except this visit's own sightings when editing.
    private var earlierSpots: [EarlierSpot] {
        let own = Set(editing?.sightings.map(\.id) ?? [])
        let groups = Dictionary(grouping: sightingStore.sightings.filter { !own.contains($0.id) }) {
            String(format: "%.5f,%.5f", $0.latitude, $0.longitude)
        }
        return groups.map { key, list in
            let latest = list.max { $0.date < $1.date }!
            let days = Set(list.map { Calendar.current.startOfDay(for: $0.date) })
            return EarlierSpot(id: key, coordinate: latest.coordinate, label: latest.placeName,
                               area: latest.area ?? "", country: latest.country,
                               dates: Array(days), species: Set(list.map(\.speciesID)).count)
        }
    }

    /// The closest earlier spot within 1 km of the pin — unless the pin is already on it.
    private var nearestEarlierSpot: (spot: EarlierSpot, metres: Double)? {
        guard let coordinate, locationChanged || editing == nil else { return nil }
        let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let best = earlierSpots
            .map { ($0, here.distance(from: CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude))) }
            .min { $0.1 < $1.1 }
        guard let best, best.1 <= 1000, best.1 >= 1 else { return nil }
        return (best.0, best.1)
    }

    /// Put the pin exactly on an earlier spot, with its park, label and country.
    private func use(_ spot: EarlierSpot) {
        if let park, !park.region.contains(spot.coordinate) { self.park = nil }
        coordinate = spot.coordinate
        locationChanged = true
        area = spot.area
        areaEdited = !spot.area.isEmpty
        placeName = spot.label
        labelEdited = true
        country = spot.country
        if spot.area.isEmpty || spot.country == nil {
            // Old sighting without park/country: look them up (keeps the label).
            describe(spot.coordinate)
        }
    }

    private func setLocation(_ c: CLLocationCoordinate2D) {
        // A pin outside the park's box means a new place: suggestions switch to the pin.
        if let park, !park.region.contains(c) { self.park = nil }
        coordinate = c
        locationChanged = true
        labelEdited = false   // a new spot gets a new label
        describe(c)
    }

    /// Ask Apple Maps about the pin: park (or one you used nearby, or the town),
    /// a label for the spot, and the country. Never overwrites what you typed.
    private func describe(_ c: CLLocationCoordinate2D) {
        lookingUp = true
        Task {
            let spot = await Places.describeSpot(c)
            guard coordinate?.latitude == c.latitude, coordinate?.longitude == c.longitude else { return }   // pin moved again
            country = spot.country
            if !areaEdited { area = sightingStore.area(for: spot, at: c) }
            if !labelEdited { placeName = spot.label }
            lookingUp = false
        }
    }

    private func save() {
        guard let coordinate, !chosen.isEmpty else { return }
        let areaName = area.trimmingCharacters(in: .whitespaces)
        let label = placeName.trimmingCharacters(in: .whitespaces)
        let place = !label.isEmpty ? label
            : !areaName.isEmpty ? areaName
            : String(format: "%.4f, %.4f", coordinate.latitude, coordinate.longitude)
        let note = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        func fresh(_ species: Species) -> Sighting {
            Sighting(speciesID: species.id, date: date,
                     latitude: coordinate.latitude, longitude: coordinate.longitude,
                     placeName: place, area: areaName, country: country, notes: note)
        }
        if let editing {
            // Kept species: same sighting, new date/place/notes. Untouched: deleted. New: added.
            let keep = Set(chosen.map(\.id))
            var updated: [Sighting] = [], deleted: Set<UUID> = []
            for var s in editing.sightings {
                guard keep.contains(s.speciesID) else { deleted.insert(s.id); continue }
                s.date = date; s.notes = note; s.area = areaName
                if locationChanged {
                    s.latitude = coordinate.latitude; s.longitude = coordinate.longitude
                    s.placeName = place; s.country = country
                } else if editing.spots.count == 1, labelEdited {
                    s.placeName = place
                }
                updated.append(s)
            }
            let had = Set(editing.speciesIDs)
            let added = chosen.filter { !had.contains($0.id) }.map(fresh)
            sightingStore.apply(adding: added, updating: updated, deleting: deleted)
            if let any = updated.first ?? added.first { onSave?(Visit.key(for: any)) }
        } else {
            let new = chosen.map(fresh)
            sightingStore.apply(adding: new, updating: [], deleting: [])
            if let any = new.first { onSave?(Visit.key(for: any)) }
        }
        dismiss()
    }
}

private extension MKCoordinateRegion {
    func contains(_ c: CLLocationCoordinate2D) -> Bool {
        abs(c.latitude - center.latitude) <= span.latitudeDelta / 2
            && abs(c.longitude - center.longitude) <= span.longitudeDelta / 2
    }
}
