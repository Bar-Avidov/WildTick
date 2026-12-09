import SwiftUI
import MapKit

/// Everything about one species: photo, names, links, and your sightings of it.
struct SpeciesDetailView: View {
    let species: Species
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(AppNavigation.self) private var nav
    @Environment(RarityStore.self) private var rarityStore
    @State private var showingLogSheet = false

    /// One line of the Order/Family table: English name in bold, Latin in italics.
    @ViewBuilder private func taxonRow(_ label: String, latin: String?) -> some View {
        if let latin {
            GridRow {
                Text(label).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    if let english = speciesStore.english(latin) {
                        Text(english).fontWeight(.medium)
                        Text("·").foregroundStyle(.tertiary)
                    }
                    Text(latin).italic().foregroundStyle(.secondary)
                }
            }
        }
    }

    var body: some View {
        let mine = sightingStore.sightings(of: species.id)

        let park = nav.cameFromExplore ? nav.exploreTarget : nil

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let park { backToParkBar(park) }

                // Top: names and info on the left, photo on the right.
                // If the panel is too narrow for both side by side, the photo goes on top instead.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) {
                        info(mine)
                            .frame(minWidth: 240, maxWidth: .infinity, alignment: .leading)
                        photo
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        photo
                        info(mine)
                    }
                }

                // Wikipedia's opening paragraph.
                AboutSection(species: species)

                Divider()
                // Mini range map (+ your sightings as red pins) and continent chips.
                RangeSection(species: species, sightings: mine)

                // "Often confused with" — helps tell similar animals apart.
                LookAlikesSection(species: species)

                if !mine.isEmpty {
                    Divider()
                    Text("Your sightings").font(.headline)
                    ForEach(mine) { s in
                        SightingRow(sighting: s)
                    }
                }
            }
            .padding(20)
        }
        .sheet(isPresented: $showingLogSheet) {
            LogSightingSheet(species: species)
        }
    }

    /// "‹ Back to Kruger National Park" — returns to Explore exactly as you left it.
    private func backToParkBar(_ park: ExploreTarget) -> some View {
        HStack {
            Button {
                nav.screen = .explore
            } label: {
                Label("Back to \(park.title)", systemImage: "chevron.left")
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("[", modifiers: .command)
            .help("Back to Explore (⌘[)")
            Spacer()
            Button {
                nav.cameFromExplore = false
            } label: {
                Image(systemName: "xmark").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Hide the park for this page")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    /// Names, order/family, links, seen status and the "I saw it!" button.
    private func info(_ mine: [Sighting]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(species.displayName).font(.largeTitle.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Text(species.scientificName).font(.title3).italic().foregroundStyle(.secondary)
                if let status = species.status {
                    StatusBadge(status: status, long: true).padding(.top, 2)
                }
                if let rarity = rarityStore.rarity(of: species) {
                    RarityBadge(rarity: rarity, wildSightings: rarityStore.count(of: species), long: true)
                        .padding(.top, 2)
                }
            }

            // "Order  Carnivorans · Carnivora" / "Family  Felids · Felidae"
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                taxonRow("Order", latin: species.order)
                taxonRow("Family", latin: species.family)
            }
            .font(.callout)

            HStack {
                Link("iNaturalist", destination: species.iNaturalistURL)
                if let wiki = species.wikipediaURL {
                    Text("·").foregroundStyle(.tertiary)
                    Link("Wikipedia", destination: wiki)
                }
            }
            .font(.callout)

            // Seen status, with the "I saw it!" button right underneath.
            VStack(alignment: .leading, spacing: 6) {
                if mine.isEmpty {
                    Label("Not seen yet", systemImage: "circle")
                        .foregroundStyle(.secondary)
                } else {
                    Label(mine.count == 1 ? "Seen once" : "Seen \(mine.count) times",
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                sawItButton
            }
        }
    }

    /// The green "I saw it!" button under the species info: a third of the panel's width.
    private var sawItButton: some View {
        Button {
            showingLogSheet = true
        } label: {
            Label("I saw it!", systemImage: "binoculars.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.green)
        .controlSize(.large)
        .containerRelativeFrame(.horizontal) { width, _ in width / 3 }
        .frame(maxWidth: .infinity, alignment: .leading)
        .keyboardShortcut("n", modifiers: .command)
        .help("Log a sighting of this species (⌘N)")
    }

    private var photo: some View {
        // The whole photo at its true shape — never cropped — and kept small:
        // at most 300 × 230 points, using iNaturalist's 500 px "medium" size.
        VStack(alignment: .trailing, spacing: 4) {
            AsyncImage(url: species.photoURL(.medium)) { image in
                image.resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } placeholder: {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.quaternary)
                    .overlay(Image(systemName: "pawprint").font(.largeTitle).foregroundStyle(.tertiary))
                    .frame(width: 300, height: 200)
            }
            .frame(maxWidth: 300, maxHeight: 230, alignment: .topTrailing)

            if let credit = species.photoAttribution {
                Text("Photo: \(credit) · via iNaturalist")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 300, alignment: .trailing)
            }
        }
    }
}

/// One of your sightings. Click it to open that day in the Journal; the ⋯ menu
/// (or right-click) changes the species or deletes it.
struct SightingRow: View {
    let sighting: Sighting
    @Environment(SightingStore.self) private var sightingStore
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(AppNavigation.self) private var nav
    @State private var changing = false
    @State private var confirmDelete = false
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: openInJournal) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "mappin.circle.fill").foregroundStyle(.red).font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sighting.displayPlace).fontWeight(.medium)
                        Text(sighting.date.formatted(date: .long, time: .omitted))
                            .font(.caption).foregroundStyle(.secondary)
                        if !sighting.notes.isEmpty {
                            Text(sighting.notes).font(.callout)
                        }
                    }
                    Spacer()
                    Label("Open in Journal", systemImage: "book")
                        .font(.caption).foregroundStyle(hovering ? Color.accentColor : .secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open this day in the Journal")

            Menu {
                Button("Open in Journal", action: openInJournal)
                Button("Change Species…") { changing = true }
                Divider()
                Button("Delete Sighting…", role: .destructive) { confirmDelete = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Change species or delete")
        }
        .padding(10)
        .background(.quaternary.opacity(hovering ? 0.8 : 0.5), in: RoundedRectangle(cornerRadius: 8))
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Open in Journal", action: openInJournal)
            Button("Change Species…") { changing = true }
            Button("Delete Sighting…", role: .destructive) { confirmDelete = true }
        }
        .sheet(isPresented: $changing) { ChangeSpeciesSheet(sighting: sighting) }
        .confirmationDialog("Delete this sighting?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { sightingStore.delete(sighting) }
        } message: {
            Text("\(speciesStore.byID[sighting.speciesID]?.displayName ?? "This species") at \(sighting.displayPlace), \(sighting.date.formatted(date: .long, time: .omitted)). The other species of that day stay. This can't be undone.")
        }
    }

    private func openInJournal() {
        nav.journalSelectedID = Visit.key(for: sighting)
        nav.screen = .journal
    }
}
