import SwiftUI
import MapKit

/// The "I saw it!" form. Can open with the species already chosen
/// (from a species page) or with the location already chosen (from the big map).
struct LogSightingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore

    @State private var species: Species?
    @State private var speciesQuery = ""
    @State private var date = Date()
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var placeName = ""
    @State private var country: String?
    @State private var notes = ""
    @State private var placeQuery = ""
    @State private var placeResults: [Places.Result] = []
    @State private var camera: MapCameraPosition

    init(species: Species? = nil, coordinate: CLLocationCoordinate2D? = nil) {
        _species = State(initialValue: species)
        _coordinate = State(initialValue: coordinate)
        _camera = State(initialValue: coordinate.map {
            .region(MKCoordinateRegion(center: $0, span: .init(latitudeDelta: 3, longitudeDelta: 3)))
        } ?? .automatic)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Log a sighting").font(.title2.bold()).padding(.top, 16)

            Form {
                speciesSection
                Section("When") {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                }
                whereSection
                Section("Notes") {
                    TextEditor(text: $notes)
                        .frame(minHeight: 60)
                        .font(.body)
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if species == nil || coordinate == nil {
                    Text(species == nil ? "Choose a species" : "Set a location on the map")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("Save Sighting", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(species == nil || coordinate == nil)
            }
            .padding(16)
        }
        .frame(width: 580, height: 780)
        .onAppear {
            // Opened from the big map with a location already: name it.
            if let coordinate, placeName.isEmpty { describe(coordinate) }
        }
    }

    // MARK: - Species

    @ViewBuilder private var speciesSection: some View {
        Section("Species") {
            if let species {
                HStack(spacing: 10) {
                    SpeciesThumbnail(url: species.photoURL(.small), size: 44)
                    VStack(alignment: .leading) {
                        Text(species.displayName).fontWeight(.semibold)
                        Text(species.scientificName).font(.caption).italic().foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Change") { self.species = nil }
                }
            } else {
                TextField("Search by common or scientific name", text: $speciesQuery)
                ForEach(speciesStore.search(speciesQuery, limit: 8)) { s in
                    Button {
                        species = s
                    } label: {
                        HStack {
                            SpeciesThumbnail(url: s.photoURL(.small), size: 28)
                            Text(s.displayName)
                            Text(s.scientificName).italic().foregroundStyle(.secondary)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Where

    @ViewBuilder private var whereSection: some View {
        Section("Where") {
            HStack {
                TextField("Search a place, e.g. Masai Mara", text: $placeQuery)
                    .onSubmit(searchPlaces)
                Button("Search", action: searchPlaces)
            }
            ForEach(placeResults.prefix(5)) { r in
                Button {
                    placeResults = []
                    setLocation(r.coordinate, name: [r.name, r.subtitle].filter { !$0.isEmpty }.joined(separator: ", "))
                    camera = .region(MKCoordinateRegion(center: r.coordinate,
                                                        span: .init(latitudeDelta: 1.5, longitudeDelta: 1.5)))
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

            MapReader { proxy in
                Map(position: $camera) {
                    if let coordinate {
                        Marker(species?.displayName ?? "Sighting", systemImage: "pawprint.fill",
                               coordinate: coordinate)
                            .tint(.red)
                    }
                }
                .mapStyle(.hybrid)
                .onTapGesture { point in
                    if let c = proxy.convert(point, from: .local) { setLocation(c, name: nil) }
                }
            }
            .frame(height: 230)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Text("Click the map to place the pin exactly where you saw it.")
                .font(.caption).foregroundStyle(.secondary)

            TextField("Place name", text: $placeName)
        }
    }

    // MARK: - Actions

    private func searchPlaces() {
        let q = placeQuery
        guard !q.isEmpty else { return }
        Task { placeResults = await Places.search(q) }
    }

    private func setLocation(_ c: CLLocationCoordinate2D, name: String?) {
        coordinate = c
        if let name { placeName = name }
        describe(c, keepName: name != nil)
    }

    /// Ask Apple Maps what's at this point (fills place name + country).
    private func describe(_ c: CLLocationCoordinate2D, keepName: Bool = false) {
        Task {
            let d = await Places.describe(c)
            country = d.country
            if !keepName { placeName = d.place }
        }
    }

    private func save() {
        guard let species, let coordinate else { return }
        sightingStore.add(Sighting(
            speciesID: species.id,
            date: date,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            placeName: placeName.isEmpty
                ? String(format: "%.4f, %.4f", coordinate.latitude, coordinate.longitude)
                : placeName,
            country: country,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        ))
        dismiss()
    }
}
