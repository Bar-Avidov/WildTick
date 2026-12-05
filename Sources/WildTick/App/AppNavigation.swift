import Observation

/// Which screen is showing, which species is selected, and filters other screens can set.
/// Shared so that e.g. clicking "Bats" on the Tree opens the Species list filtered to bats,
/// or clicking a look-alike / checklist entry opens that species.
@MainActor @Observable
final class AppNavigation {
    var screen: Screen = .species
    /// Latin order name to filter the species list by (nil = all orders).
    var orderFilter: String?
    /// The species shown on the right of the Species screen.
    var selectedSpeciesID: Int?
    /// The park / point the Explore screen is showing.
    var exploreTarget: ExploreTarget?
    /// The species last opened from Explore (stays highlighted when you come back).
    var exploreSelectedID: Int?
    /// True when the species page was opened from Explore: shows "‹ Back to <park>"
    /// and that park's sightings on the species page.
    var cameFromExplore = false
    /// The visit selected on the Journal screen (kept while you look at other screens).
    var journalSelectedID: String?

    /// Jump to a species page from anywhere in the app.
    func show(species id: Int) {
        selectedSpeciesID = id
        screen = .species
    }

    /// Open a species from Explore, remembering the park so we can come back.
    func showFromExplore(species id: Int) {
        exploreSelectedID = id
        cameFromExplore = true
        show(species: id)
    }

    /// Start exploring a new park / point.
    func explore(_ target: ExploreTarget) {
        exploreTarget = target
        exploreSelectedID = nil
        screen = .explore
    }
}
