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
                .frame(minWidth: 1000, minHeight: 650)
                .task { await speciesStore.load() }
        }
        .commands {
            CommandGroup(replacing: .newItem) {}   // no "New Window" clutter
        }
    }
}
