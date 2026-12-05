import SwiftUI
import MapKit

/// "What could I see here?" — search a park (or click the big map), get every species
/// recorded there, most-observed first, with the ones you haven't seen highlighted.
/// Pick a species to see where people saw it, on a map and as a list.
struct ExploreScreen: View {
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(ExploreStore.self) private var exploreStore
    @Environment(AppNavigation.self) private var nav

    @State private var query = ""
    @State private var loggingVisit = false
    /// Remembered between visits, so coming back from a species page looks the same.
    @AppStorage("exploreNewOnly") private var newOnly = false

    private let suggestions = ["Kruger National Park", "Serengeti", "Yellowstone", "Pantanal", "Borneo", "Masai Mara"]

    var body: some View {
        HSplitView {
            leftColumn
                .frame(minWidth: 340, idealWidth: 400, maxWidth: 520)
            rightColumn
                .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Explore")
        .onAppear {
            // Coming back from a species page: show the park's name in the search box again.
            if query.isEmpty, let target = nav.exploreTarget {
                switch target {
                case .place(let p): query = p.name
                case .point(_, _, _, let name): query = name
                }
            }
        }
        .task(id: nav.exploreTarget) {
            if let target = nav.exploreTarget {
                await exploreStore.loadSpecies(in: target, groupID: speciesStore.group.id)
            }
        }
    }

    // MARK: - Left: search + species list

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            searchBar.padding(10)
            Divider()
            if !exploreStore.placeResults.isEmpty || !exploreStore.appleResults.isEmpty {
                placeResults
            } else if exploreStore.noResults {
                ContentUnavailableView("No places found", systemImage: "magnifyingglass",
                                       description: Text("Try another spelling, or use **What's here?** on the Map and click the spot."))
            } else if let target = nav.exploreTarget {
                speciesList(for: target)
            } else {
                emptyState
            }
        }
    }

    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search a national park, reserve or place", text: $query)
                .textFieldStyle(.plain)
                .onSubmit(search)
            if !query.isEmpty {
                Button { query = ""; exploreStore.clearPlaceResults() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }

    /// Two kinds of results:
    /// - iNaturalist places: official park outlines → only sightings inside the park.
    /// - Apple Maps places: just a point → sightings within 10 km (change it with the radius picker).
    private var placeResults: some View {
        List {
            if !exploreStore.placeResults.isEmpty {
                Section("Parks & places on iNaturalist") {
                    ForEach(exploreStore.placeResults) { place in
                        Button { choose(place) } label: {
                            Label(place.name, systemImage: "mappin.and.ellipse")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !exploreStore.appleResults.isEmpty {
                Section {
                    ForEach(exploreStore.appleResults) { place in
                        Button { choose(place) } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(place.name)
                                    if !place.subtitle.isEmpty {
                                        Text(place.subtitle).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            } icon: {
                                Image(systemName: "scope")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("On Apple Maps · explores around the spot")
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What could I see here?").font(.title2.bold())
            Text("Search a national park, reserve or any place to see every mammal recorded there on iNaturalist — most observed first, with the ones you haven't seen yet highlighted.")
                .foregroundStyle(.secondary)
            Text("Or use **What's here?** on the Map to explore around any point.")
                .font(.callout).foregroundStyle(.secondary)
            Text("Try:").font(.headline).padding(.top, 6)
            ForEach(suggestions, id: \.self) { s in
                Button(s) { query = s; search(pickFirst: true) }
                    .buttonStyle(.link)
            }
            Spacer()
        }
        .padding(16)
    }

    @ViewBuilder private func speciesList(for target: ExploreTarget) -> some View {
        let key = target.key
        let seen = sightingStore.seenSpeciesIDs
        // Only species in our (living, wild) list; keep iNaturalist's most-observed-first order.
        let all = (exploreStore.speciesCounts[key] ?? [])
            .compactMap { c in speciesStore.byID[c.taxonID].map { (species: $0, count: c.count) } }
        let shown = newOnly ? all.filter { !seen.contains($0.species.id) } : all
        let maxCount = max(all.first?.count ?? 1, 1)
        let seenHere = all.filter { seen.contains($0.species.id) }.count

        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(target.title).font(.title3.bold()).lineLimit(2)
                    Spacer()
                    Button { loggingVisit = true } label: {
                        Label("I was here", systemImage: "plus.circle.fill")
                    }
                    .help("Log a visit: tick every species you saw here, with one date")
                    .sheet(isPresented: $loggingVisit) { LogSightingSheet(park: target) }
                }
                if exploreStore.speciesCounts[key] != nil {
                    Text("\(all.count) \(speciesStore.group.name.lowercased()) recorded · you've seen \(seenHere) · **\(all.count - seenHere) new for you**")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if case .point(let lat, let lng, let r, let name) = target {
                    Picker("Radius", selection: Binding(
                        get: { r },
                        set: { nav.exploreTarget = .point(latitude: lat, longitude: lng, radiusKm: $0, name: name) })) {
                        ForEach([5, 10, 25, 50, 100], id: \.self) { Text("\($0) km").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Picker("Show", selection: $newOnly) {
                    Text("All species").tag(false)
                    Text("New for me").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if exploreStore.loading.contains(key) {
                ProgressView("Asking iNaturalist…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = exploreStore.errors[key] {
                ContentUnavailableView(error, systemImage: "wifi.exclamationmark")
            } else {
                // Clicking a species shows its sightings here on the right;
                // the "Open species page" button there takes you to its page.
                ScrollViewReader { proxy in
                    List(shown, id: \.species.id, selection: Binding(
                        get: { nav.exploreSelectedID },
                        set: { nav.exploreSelectedID = $0 })) { item in
                        ExploreSpeciesRow(species: item.species, count: item.count, maxCount: maxCount,
                                          isSeen: seen.contains(item.species.id))
                            .tag(item.species.id)
                    }
                    .listStyle(.inset)
                    .onAppear {
                        // Back from a species page: scroll to where you were.
                        if let id = nav.exploreSelectedID { proxy.scrollTo(id, anchor: .center) }
                    }
                }
                Text("Sorted by number of iNaturalist observations here — a rough guide to how likely you are to see each one.")
                    .font(.caption2).foregroundStyle(.tertiary)
                    .padding(.horizontal, 12).padding(.bottom, 8)
            }
        }
    }

    // MARK: - Right: selected species in this place

    @ViewBuilder private var rightColumn: some View {
        if let target = nav.exploreTarget, let id = nav.exploreSelectedID, let species = speciesStore.byID[id] {
            // A species picked: its sightings in this place, plus a button to its page.
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    selectedHeader(species)
                    ParkSightingsSection(species: species, target: target)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id("\(target.key)|\(id)")
        } else if let target = nav.exploreTarget {
            // Overview: every mammal sighting in the place, as dots.
            VStack(alignment: .leading, spacing: 8) {
                Text("Every \(speciesStore.group.name.lowercased()) sighting here").font(.headline)
                Text("Click a species on the left to see where it was seen here.")
                    .font(.caption).foregroundStyle(.secondary)
                ObservationsMapView(region: target.region,
                                    tileTemplate: ExploreStore.pointsTileTemplate(taxonID: speciesStore.group.id, target: target),
                                    cacheKey: "points-\(speciesStore.group.id)-\(target.key)",
                                    observations: [],
                                    selectedID: .constant(nil))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .id(target.key)
            }
            .padding(14)
        } else {
            ContentUnavailableView("Choose a place", systemImage: "map",
                                   description: Text("Search for a park on the left."))
        }
    }

    /// Photo, names, and the "Open species page" button (remembers the park for "‹ Back").
    private func selectedHeader(_ species: Species) -> some View {
        HStack(alignment: .center, spacing: 12) {
            PhotoFrame(url: species.photoURL(.small), width: 96, height: 72, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(species.displayName).font(.title2.bold()).lineLimit(1)
                    if let status = species.status, status >= .nearThreatened { StatusBadge(status: status) }
                }
                Text(species.scientificName).italic().foregroundStyle(.secondary)
                Button {
                    nav.showFromExplore(species: species.id)
                } label: {
                    Label("Open species page", systemImage: "arrow.right.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
                .help("Open the full species page. “‹ Back” brings you here again.")
            }
            Spacer()
        }
    }

    // MARK: - Actions

    private func search() { search(pickFirst: false) }

    private func search(pickFirst: Bool) {
        let q = query
        Task {
            await exploreStore.searchPlaces(q)
            if pickFirst, let first = exploreStore.placeResults.first { choose(first) }
        }
    }

    private func choose(_ place: INatPlace) {
        query = place.name
        exploreStore.clearPlaceResults()
        nav.explore(.place(place))
    }

    /// Apple Maps result: no park outline, so explore a 10 km circle around it.
    private func choose(_ place: Places.Result) {
        query = place.name
        exploreStore.clearPlaceResults()
        nav.explore(.point(latitude: place.latitude, longitude: place.longitude, radiusKm: 10, name: place.name))
    }
}

/// A species in the place list: photo, names, status, how often it's recorded here, seen tick.
struct ExploreSpeciesRow: View {
    let species: Species
    let count: Int
    let maxCount: Int
    let isSeen: Bool
    @Environment(RarityStore.self) private var rarityStore

    var body: some View {
        HStack(spacing: 10) {
            PhotoFrame(url: species.photoURL(.small), width: 56, height: 42)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(species.displayName).fontWeight(isSeen ? .regular : .semibold).lineLimit(1)
                    if let status = species.status, status >= .nearThreatened { StatusBadge(status: status) }
                }
                HStack(spacing: 6) {
                    Text(species.scientificName).font(.caption).italic().foregroundStyle(.secondary).lineLimit(1)
                    if let rarity = rarityStore.rarity(of: species) { RarityBadge(rarity: rarity) }
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(count.formatted()) obs").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                // Relative "likelihood" bar: full = the most-observed species here.
                Capsule().fill(Color.orange.opacity(0.25))
                    .frame(width: 60, height: 5)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color.orange)
                            .frame(width: max(3, 60 * sqrt(Double(count) / Double(maxCount))), height: 5)
                    }
            }
            if isSeen {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Image(systemName: "sparkle").foregroundStyle(.orange).help("New for you")
            }
        }
        .padding(.vertical, 2)
    }
}

/// "Seen in <park>": shown on the right of Explore when you pick a species.
/// Map with every sighting of this species in the place (dots) + the latest 50 (pins),
/// then the list of those sightings.
struct ParkSightingsSection: View {
    let species: Species
    let target: ExploreTarget
    @Environment(ExploreStore.self) private var exploreStore
    @State private var selectedObservationID: Int?
    @State private var showAll = false

    var body: some View {
        let key = ExploreStore.observationsKey(target, species.id)
        let obs = exploreStore.observations[key] ?? []
        let total = exploreStore.observationTotals[key] ?? 0
        let visible = showAll ? obs : Array(obs.prefix(8))

        VStack(alignment: .leading, spacing: 8) {
            Text("Seen in \(target.title)").font(.headline)
            if exploreStore.loading.contains(key) {
                ProgressView().controlSize(.small)
            } else if let error = exploreStore.errors[key] {
                Text(error).font(.callout).foregroundStyle(.secondary)
            } else if total == 0 {
                Text("No iNaturalist sightings of the \(species.displayName) here.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("\(total.formatted()) sightings on iNaturalist · dots show all of them, pins the latest \(obs.count)")
                    .font(.caption).foregroundStyle(.secondary)

                ObservationsMapView(region: target.region,
                                    tileTemplate: ExploreStore.pointsTileTemplate(taxonID: species.id, target: target),
                                    cacheKey: "points-\(species.id)-\(target.key)",
                                    observations: obs,
                                    selectedID: $selectedObservationID)
                    .frame(maxWidth: 560, minHeight: 340, maxHeight: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                if obs.contains(where: \.obscured) {
                    Label("Grey pins are approximate: iNaturalist blurs locations of threatened species (by up to ~20 km) to protect them from poachers.",
                          systemImage: "eye.slash")
                        .font(.caption).foregroundStyle(.secondary)
                }

                // Latest sightings; click one to highlight it on the map.
                VStack(spacing: 2) {
                    ForEach(visible) { o in
                        ObservationRow(observation: o)
                            .padding(.horizontal, 6)
                            .background(selectedObservationID == o.id ? Color.accentColor.opacity(0.15) : .clear,
                                        in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                            .onTapGesture { selectedObservationID = o.id }
                    }
                }
                .frame(maxWidth: 560)
                if obs.count > visible.count {
                    Button("Show all \(obs.count) latest sightings") { showAll = true }
                        .buttonStyle(.link)
                }
            }
        }
        .task { await exploreStore.loadObservations(of: species.id, in: target) }
    }
}

/// One iNaturalist sighting: photo, date, place, observer, "approximate" flag, link.
struct ObservationRow: View {
    let observation: INatObservation

    var body: some View {
        HStack(spacing: 10) {
            PhotoFrame(url: observation.photoURL, width: 56, height: 42)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(observation.date ?? "Unknown date").fontWeight(.medium)
                    if observation.obscured {
                        Label("approximate", systemImage: "eye.slash")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text([observation.placeGuess, observation.observer.map { "by \($0)" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let url = observation.url {
                Link(destination: url) { Image(systemName: "arrow.up.right.square") }
                    .help("Open on iNaturalist")
            }
        }
        .padding(.vertical, 2)
    }
}

/// Map for Explore: iNaturalist "points" tiles (every observation as a dot) + pins for the
/// latest observations. Pins cluster when close; grey pins are blurred locations.
struct ObservationsMapView: NSViewRepresentable {
    let region: MKCoordinateRegion
    let tileTemplate: String
    let cacheKey: String
    let observations: [INatObservation]
    @Binding var selectedID: Int?

    final class Pin: MKPointAnnotation {
        var observationID = 0
        var obscured = false
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> MKMapView {
        let map = MKMapView(frame: NSRect(x: 0, y: 0, width: 600, height: 340))
        map.delegate = context.coordinator
        map.preferredConfiguration = MKStandardMapConfiguration(emphasisStyle: .muted)
        map.showsZoomControls = true
        map.setRegion(region, animated: false)
        map.addOverlay(INatTileOverlay(template: tileTemplate, cacheKey: cacheKey), level: .aboveRoads)
        return map
    }

    func updateNSView(_ map: MKMapView, context: Context) {
        context.coordinator.parent = self
        let ids = observations.map(\.id)
        if ids != context.coordinator.shownIDs {
            context.coordinator.shownIDs = ids
            map.removeAnnotations(map.annotations)
            map.addAnnotations(observations.map { o in
                let pin = Pin()
                pin.coordinate = o.coordinate
                pin.title = o.date
                pin.subtitle = o.obscured ? "Approximate location" : o.placeGuess
                pin.observationID = o.id
                pin.obscured = o.obscured
                return pin
            })
        }
        // Clicking a row in the list highlights its pin.
        if let id = selectedID, id != context.coordinator.selectedOnMap,
           let pin = map.annotations.compactMap({ $0 as? Pin }).first(where: { $0.observationID == id }) {
            context.coordinator.selectedOnMap = id
            map.setCenter(pin.coordinate, animated: true)
            map.selectAnnotation(pin, animated: true)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: ObservationsMapView
        var shownIDs: [Int] = []
        var selectedOnMap: Int?

        init(_ parent: ObservationsMapView) { self.parent = parent }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tiles = overlay as? MKTileOverlay { return MKTileOverlayRenderer(tileOverlay: tiles) }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let cluster = annotation as? MKClusterAnnotation {
                let view = MKMarkerAnnotationView(annotation: cluster, reuseIdentifier: "cluster")
                view.markerTintColor = .systemOrange
                return view
            }
            guard let pin = annotation as? Pin else { return nil }
            let view = MKMarkerAnnotationView(annotation: pin, reuseIdentifier: "obs")
            view.clusteringIdentifier = "obs"
            view.canShowCallout = true
            view.markerTintColor = pin.obscured ? .systemGray : .systemOrange
            view.glyphImage = NSImage(systemSymbolName: pin.obscured ? "eye.slash" : "binoculars.fill",
                                      accessibilityDescription: nil)
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let pin = view.annotation as? Pin else { return }
            selectedOnMap = pin.observationID
            parent.selectedID = pin.observationID
        }
    }
}
