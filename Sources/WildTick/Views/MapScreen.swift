import SwiftUI
import MapKit

/// The world map of all your sightings.
struct MapScreen: View {
    enum Style: String, CaseIterable, Identifiable {
        case standard = "Map", satellite = "Satellite", hybrid = "Hybrid"
        var id: String { rawValue }
        var mapStyle: MapStyle {
            switch self {
            case .standard: .standard(elevation: .realistic)
            case .satellite: .imagery(elevation: .realistic)
            case .hybrid: .hybrid(elevation: .realistic)
            }
        }
    }

    /// Wrapper so a map location can open a sheet.
    struct NewSightingLocation: Identifiable {
        let id = UUID()
        let coordinate: CLLocationCoordinate2D
    }

    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(AppNavigation.self) private var nav

    @State private var camera: MapCameraPosition = .automatic
    @State private var style: Style = .hybrid
    @State private var selected: Sighting?
    @State private var droppingPin = false
    /// "What's here?" mode: the next click opens Explore around that point.
    @State private var exploringPoint = false
    @State private var newLocation: NewSightingLocation?
    @State private var placeQuery = ""
    @State private var placeResults: [Places.Result] = []

    var body: some View {
        MapReader { proxy in
            Map(position: $camera) {
                ForEach(sightingStore.sightings) { s in
                    Annotation(speciesStore.byID[s.speciesID]?.displayName ?? "Sighting",
                               coordinate: s.coordinate, anchor: .bottom) {
                        SightingPin(species: speciesStore.byID[s.speciesID],
                                    isSelected: selected?.id == s.id)
                            .onTapGesture { selected = s }
                    }
                }
            }
            .mapStyle(style.mapStyle)
            .mapControls {
                MapZoomStepper()
                MapCompass()
                MapScaleView()
            }
            .onTapGesture { point in
                guard let c = proxy.convert(point, from: .local) else { return }
                if droppingPin {
                    droppingPin = false
                    newLocation = NewSightingLocation(coordinate: c)
                } else if exploringPoint {
                    exploringPoint = false
                    Task {
                        let name = await Places.describe(c).place
                        nav.explore(.point(latitude: c.latitude, longitude: c.longitude, radiusKm: 25, name: name))
                    }
                }
            }
        }
        .overlay(alignment: .top) { topOverlay }
        .overlay(alignment: .bottom) {
            if let selected { SightingCard(sighting: selected) { self.selected = nil } }
        }
        .toolbar {
            ToolbarItem {
                Picker("Style", selection: $style) {
                    ForEach(Style.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            ToolbarItem {
                Button {
                    exploringPoint.toggle()
                    droppingPin = false
                    selected = nil
                } label: {
                    Label(exploringPoint ? "Cancel" : "What's here?",
                          systemImage: exploringPoint ? "xmark" : "binoculars")
                }
                .help("Click, then click anywhere on the map to see which animals were recorded around there")
            }
            ToolbarItem {
                Button {
                    droppingPin.toggle()
                    exploringPoint = false
                    selected = nil
                } label: {
                    Label(droppingPin ? "Cancel" : "Drop Pin",
                          systemImage: droppingPin ? "xmark" : "mappin.and.ellipse")
                }
                .help("Click, then click the map where you saw an animal")
            }
        }
        .searchable(text: $placeQuery, placement: .toolbar, prompt: "Go to a place")
        .onSubmit(of: .search) {
            let q = placeQuery
            Task { placeResults = await Places.search(q) }
        }
        .sheet(item: $newLocation) { loc in
            LogSightingSheet(coordinate: loc.coordinate)
        }
        .navigationTitle("Map")
    }

    @ViewBuilder private var topOverlay: some View {
        VStack(spacing: 8) {
            if exploringPoint {
                Label("Click anywhere to see what lives around there", systemImage: "binoculars")
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Color.orange, in: Capsule())
                    .foregroundStyle(.white)
            }
            if droppingPin {
                Label("Click on the map where you saw it", systemImage: "hand.point.up.left")
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.tint, in: Capsule())
                    .foregroundStyle(.white)
            }
            if !placeResults.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(placeResults.prefix(6)) { r in
                        Button {
                            camera = .region(MKCoordinateRegion(center: r.coordinate,
                                                                span: .init(latitudeDelta: 2, longitudeDelta: 2)))
                            placeResults = []
                        } label: {
                            VStack(alignment: .leading) {
                                Text(r.name)
                                Text(r.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }
                .frame(width: 320)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.top, 12)
    }
}

/// A round photo pin for the map.
struct SightingPin: View {
    let species: Species?
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 0) {
            SpeciesThumbnail(url: species?.photoURL(.small), size: isSelected ? 48 : 36)
                .clipShape(Circle())
                .overlay(Circle().stroke(isSelected ? Color.accentColor : .white, lineWidth: 3))
                .shadow(radius: 3)
            Image(systemName: "triangle.fill")
                .font(.system(size: 9))
                .rotationEffect(.degrees(180))
                .foregroundStyle(isSelected ? Color.accentColor : .white)
                .offset(y: -3)
        }
        .animation(.snappy, value: isSelected)
    }
}

/// The card at the bottom of the map when you click a pin.
struct SightingCard: View {
    let sighting: Sighting
    let close: () -> Void
    @Environment(SpeciesStore.self) private var speciesStore

    var body: some View {
        let species = speciesStore.byID[sighting.speciesID]
        HStack(alignment: .top, spacing: 12) {
            SpeciesThumbnail(url: species?.photoURL(.small), size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(species?.displayName ?? "Unknown species").font(.headline)
                if let species {
                    Text(species.scientificName).font(.caption).italic().foregroundStyle(.secondary)
                }
                Text("\(sighting.displayPlace) · \(sighting.date.formatted(date: .abbreviated, time: .omitted))")
                    .font(.callout)
                if !sighting.notes.isEmpty {
                    Text(sighting.notes).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            Spacer()
            Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title3) }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: 460)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(20)
    }
}
