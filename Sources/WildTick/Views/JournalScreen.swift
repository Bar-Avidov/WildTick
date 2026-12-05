import SwiftUI
import MapKit

/// Journal: every visit — a place on a date, with all the species you saw there —
/// newest first. Pick one to see it, edit it (date, place, notes, species), add more
/// species to it, or delete it.
struct JournalScreen: View {
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(AppNavigation.self) private var nav

    @State private var query = ""
    @State private var editingVisit: Visit?
    @State private var addingVisit = false
    @State private var confirmDelete: Visit?

    var body: some View {
        let visits = filtered(sightingStore.visits)
        let selected = visits.first { $0.id == nav.journalSelectedID }

        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search places, countries, species", text: $query).textFieldStyle(.plain)
                    }
                    .padding(7)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    Button { addingVisit = true } label: { Image(systemName: "plus") }
                        .help("New visit")
                }
                .padding(10)
                Divider()
                if sightingStore.sightings.isEmpty {
                    ContentUnavailableView("No visits yet", systemImage: "book.closed",
                                           description: Text("Click + to log a day out: one place and date, every species you saw."))
                } else {
                    visitList(visits)
                }
            }
            .frame(minWidth: 320, idealWidth: 380, maxWidth: 480)

            Group {
                if let selected {
                    VisitDetail(visit: selected,
                                edit: { editingVisit = selected },
                                delete: { confirmDelete = selected })
                } else {
                    ContentUnavailableView("Choose a visit", systemImage: "book",
                                           description: Text("Pick a day on the left to see and edit it."))
                }
            }
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Journal")
        .onAppear {
            if nav.journalSelectedID == nil { nav.journalSelectedID = sightingStore.visits.first?.id }
        }
        .sheet(item: $editingVisit) { visit in
            LogSightingSheet(editing: visit,
                             species: visit.speciesIDs.compactMap { speciesStore.byID[$0] },
                             onSave: { nav.journalSelectedID = $0 })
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

    private func visitList(_ visits: [Visit]) -> some View {
        @Bindable var nav = nav
        let years = Dictionary(grouping: visits) { Calendar.current.component(.year, from: $0.date) }
        return List(selection: $nav.journalSelectedID) {
            ForEach(years.keys.sorted(by: >), id: \.self) { year in
                Section {
                    ForEach(years[year]!) { visit in
                        VisitRow(visit: visit).tag(visit.id)
                            .contextMenu {
                                Button("Edit Visit…") { editingVisit = visit }
                                Button("Delete Visit…", role: .destructive) { confirmDelete = visit }
                            }
                    }
                } header: {
                    let count = years[year]!.reduce(0) { $0 + $1.sightings.count }
                    Text("\(String(year)) · \(years[year]!.count) visits · \(count) sightings")
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func filtered(_ visits: [Visit]) -> [Visit] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return visits }
        return visits.filter { v in
            v.placeName.localizedCaseInsensitiveContains(q)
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
    @Environment(SpeciesStore.self) private var speciesStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(visit.date.formatted(.dateTime.day().month(.abbreviated).weekday(.abbreviated)))
                    .fontWeight(.semibold)
                Spacer()
                Text("\(visit.sightings.count) species").font(.caption).foregroundStyle(.secondary)
            }
            Text([visit.placeName, visit.country].compactMap { $0 }.uniqued().joined(separator: " · "))
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 3) {
                ForEach(visit.speciesIDs.prefix(7), id: \.self) { id in
                    SpeciesThumbnail(url: speciesStore.byID[id]?.photoURL(.small), size: 26)
                }
                if visit.sightings.count > 7 {
                    Text("+\(visit.sightings.count - 7)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// One visit, on the right: header with Edit / Delete, a small map, notes,
/// and every species as a photo card (click to open its page).
struct VisitDetail: View {
    let visit: Visit
    let edit: () -> Void
    let delete: () -> Void
    @Environment(SpeciesStore.self) private var speciesStore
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

                Map(initialPosition: .region(MKCoordinateRegion(center: visit.coordinate,
                                                                span: .init(latitudeDelta: 0.6, longitudeDelta: 0.6)))) {
                    Marker(visit.placeName, systemImage: "pawprint.fill", coordinate: visit.coordinate).tint(.red)
                }
                .mapStyle(.hybrid)
                .frame(maxWidth: 560, minHeight: 200, maxHeight: 200)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .id(visit.id)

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
    }

    private func card(_ species: Species, sighting: Sighting) -> some View {
        Button {
            nav.cameFromExplore = false
            nav.show(species: species.id)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                PhotoFrame(url: species.photoURL(.small), width: 140, height: 105, cornerRadius: 8)
                Text(species.displayName).font(.callout.weight(.semibold)).lineLimit(1)
                Text(species.scientificName).font(.caption).italic().foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 140, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open \(species.displayName)")
        .contextMenu {
            Button("Open Species Page") { nav.cameFromExplore = false; nav.show(species: species.id) }
            Button("Remove from This Visit", role: .destructive) { sightingStore.delete(sighting) }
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
