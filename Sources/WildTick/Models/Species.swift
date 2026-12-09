import Foundation

/// One species, as described by iNaturalist.
/// This is *reference data*: it comes from the internet and is cached locally.
/// You never edit a Species — you log Sightings of it.
struct Species: Codable, Identifiable, Hashable {
    /// iNaturalist's taxon id (e.g. 41944 = African Elephant). Stable forever.
    let id: Int
    let scientificName: String
    let commonName: String?
    /// Taxonomic family and order names, e.g. "Felidae" / "Carnivora".
    var family: String?
    var order: String?
    /// How many observations iNaturalist has — used to sort familiar animals first.
    let observationsCount: Int
    let photoSquareURL: URL?
    let photoMediumURL: URL?
    /// Photo credit + license, e.g. "(c) Jane Doe, some rights reserved (CC BY)".
    let photoAttribution: String?
    let wikipediaURL: URL?
    /// IUCN Red List category as iNaturalist numbers it (20 = Near Threatened … 70 = Extinct).
    /// nil = Least Concern or not assessed.
    var iucn: Int? = nil
    /// True for fossil species (cave bear, woolly rhino…). Hidden from the app.
    var extinct: Bool? = nil
    /// Which group it belongs to (Mammals 40151, Birds 3, Reptiles 26036, Amphibians 20978). Set when loaded.
    var groupID: Int? = nil

    /// What we show as the title: common name if there is one, else scientific.
    var displayName: String { commonName ?? scientificName }

    var status: ConservationStatus? { iucn.flatMap(ConservationStatus.init(rawValue:)) }

    /// iNaturalist serves every photo in several sizes; only the file name differs.
    /// All keep the photographer's original ratio, except `square` (75 px, centre-cropped
    /// by iNaturalist — we avoid it because it can cut heads off).
    enum PhotoSize: String {
        case small    // 240 px long side, ~15 KB — thumbnails, map pins
        case medium   // 500 px long side, ~60 KB — species page
    }

    func photoURL(_ size: PhotoSize) -> URL? {
        guard let base = photoSquareURL ?? photoMediumURL else { return nil }
        let replaced = base.absoluteString
            .replacingOccurrences(of: "/square.", with: "/\(size.rawValue).")
            .replacingOccurrences(of: "/medium.", with: "/\(size.rawValue).")
        return URL(string: replaced)
    }

    /// Link to the species page on iNaturalist.
    var iNaturalistURL: URL { URL(string: "https://www.inaturalist.org/taxa/\(id)")! }
}

/// A big group we can tick through, e.g. Mammals or Birds.
/// Adding birds later = adding one line here.
struct SpeciesGroup: Identifiable, Hashable {
    let id: Int          // iNaturalist taxon id of the whole group
    let name: String
    let symbol: String   // SF Symbol icon name

    static let mammals  = SpeciesGroup(id: 40151, name: "Mammals",  symbol: "pawprint")
    static let birds    = SpeciesGroup(id: 3,     name: "Birds",    symbol: "bird")
    static let reptiles = SpeciesGroup(id: 26036, name: "Reptiles", symbol: "lizard")
    /// (SF Symbols has no frog, so a water drop — most amphibians start life in water.)
    static let amphibians = SpeciesGroup(id: 20978, name: "Amphibians", symbol: "drop")
    static let all: [SpeciesGroup] = [.mammals, .birds, .reptiles, .amphibians]

    static func with(id: Int) -> SpeciesGroup? { all.first { $0.id == id } }
}
