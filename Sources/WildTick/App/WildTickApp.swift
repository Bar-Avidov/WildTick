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
    @State private var rarityStore = RarityStore(groupID: SpeciesGroup.mammals.id)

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
                .frame(minWidth: 1000, minHeight: 650)
                .task {
                    await speciesStore.load()
                    await rarityStore.loadIfNeeded()   // after, so we never hit iNaturalist twice at once
                    await sightingStore.fillMissingAreas()   // parks for older sightings (Apple Maps)
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {}   // no "New Window" clutter
        }
    }
}
