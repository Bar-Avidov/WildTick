import SwiftUI

/// The starting point of the app. Creates the two data stores once and
/// hands them to every screen through the SwiftUI "environment".
@main
struct WildTickApp: App {
    @State private var speciesStore = SpeciesStore(group: .mammals)
    @State private var sightingStore = SightingStore()
    @State private var navigation = AppNavigation()
    @State private var rangeStore = RangeStore()
    @State private var similarStore = SimilarStore()
    @State private var exploreStore = ExploreStore()
    @State private var wikiStore = WikiStore()
    @State private var rarityStore = RarityStore()
    @State private var countryShapes = CountryShapes()
    @State private var tripStore = TripStore()

    var body: some Scene {
        WindowGroup("WildTick") {
            ContentView()
                .environment(speciesStore)
                .environment(sightingStore)
                .environment(navigation)
                .environment(rangeStore)
                .environment(similarStore)
                .environment(exploreStore)
                .environment(wikiStore)
                .environment(rarityStore)
                .environment(countryShapes)
                .environment(tripStore)
                .frame(minWidth: 1000, minHeight: 650)
                .task {
                    await speciesStore.load()
                    await rarityStore.loadIfNeeded(speciesStore.group)   // after, so we never hit iNaturalist twice at once
                    await sightingStore.fillMissingAreas()   // parks for older sightings (Apple Maps)
                }
                // Switching to Birds/Reptiles: their rarity counts, once the species list is in.
                .task(id: "\(speciesStore.group.id)-\(speciesStore.state == .loaded)") {
                    if speciesStore.state == .loaded { await rarityStore.loadIfNeeded(speciesStore.group) }
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {}   // no "New Window" clutter
        }
    }
}
