import Foundation
import Observation

/// Holds the full species list for a group (mammals for now).
/// First launch: downloads from iNaturalist (~40 s) and saves a copy.
/// Later launches: reads the saved copy instantly — works offline too.
@MainActor @Observable
final class SpeciesStore {
    enum LoadState: Equatable {
        case idle
        case loading(done: Int, total: Int)
        case loaded
        case failed(String)
    }

    let group: SpeciesGroup
    private(set) var species: [Species] = []
    private(set) var byID: [Int: Species] = [:]
    private(set) var state: LoadState = .idle

    /// Orders, families and the bigger branches above them, by id.
    private(set) var taxa: [Int: HigherTaxon] = [:]
    /// Same, looked up by Latin name ("Carnivora" → Carnivorans).
    private var taxaByLatin: [String: HigherTaxon] = [:]

    /// "v2" added conservation status; an older saved list is ignored and re-downloaded once.
    private var cacheName: String { "species-v2-\(group.id).json" }
    private var oldCacheName: String { "species-\(group.id).json" }
    private var taxonomyCacheName: String { "taxonomy-\(group.id).json" }
    private let client = INaturalistClient()

    init(group: SpeciesGroup = .mammals) {
        self.group = group
    }

    /// All orders present (Latin names), sorted by their English name — for filter menus.
    var orders: [String] {
        Array(Set(species.compactMap(\.order)))
            .sorted { (english($0) ?? $0) < (english($1) ?? $1) }
    }

    /// English name for a Latin order/family name, if iNaturalist has one.
    func english(_ latin: String?) -> String? {
        guard let latin else { return nil }
        return taxaByLatin[latin]?.commonName
    }

    func load() async {
        if let cached = Storage.load([Species].self, from: cacheName), !cached.isEmpty {
            apply(cached)
        } else {
            await download()
        }
        await loadTaxonomy()
    }

    // MARK: - Taxonomy (English names + tree)

    /// From the saved copy, or 3 small requests to iNaturalist (~1 second).
    func loadTaxonomy(forceDownload: Bool = false) async {
        if !forceDownload, let cached = Storage.load([HigherTaxon].self, from: taxonomyCacheName), !cached.isEmpty {
            applyTaxonomy(cached)
            return
        }
        do {
            let orders = try await client.allTaxa(within: group.id, rank: "order")
            let families = try await client.allTaxa(within: group.id, rank: "family")

            // The branches between "Mammals" and each order (Theria, Placentalia, Afrotheria…).
            var cladeIDs: Set<Int> = [group.id]
            for o in orders {
                let a = o.ancestorIds ?? []
                if let i = a.firstIndex(of: group.id) {
                    cladeIDs.formUnion(a[(i + 1)...].filter { $0 != o.id })
                }
            }
            let clades = try await client.taxa(ids: cladeIDs.sorted())

            // Each node's parent = its nearest ancestor that is also in our set.
            let all = clades + orders + families
            let known = Set(all.map(\.id))
            let list = all.map { t in
                let ancestors = (t.ancestorIds ?? []).filter { $0 != t.id }
                return HigherTaxon(
                    id: t.id,
                    rank: t.rank ?? "",
                    name: t.name,
                    commonName: t.preferredCommonName,
                    parentID: t.id == group.id ? nil : ancestors.last(where: known.contains)
                )
            }
            Storage.save(list, to: taxonomyCacheName)
            applyTaxonomy(list)
        } catch {
            print("WildTick: couldn't load taxonomy: \(error)")   // app still works with Latin names
        }
    }

    /// Latin order name → its position in the Tree (top to bottom). Used by the "Taxonomic" sort.
    private(set) var orderRank: [String: Int] = [:]

    private func applyTaxonomy(_ list: [HigherTaxon]) {
        taxa = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        taxaByLatin = Dictionary(list.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let leaves = orderTree()?.leaves ?? []
        orderRank = Dictionary(leaves.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// The tree from the group (Mammals) down to its orders. Families are left out.
    /// Branches are kept in iNaturalist's id order, which happens to be the textbook
    /// order (Prototheria before Theria, Afrotheria → Xenarthra → Euarchontoglires → Laurasiatheria);
    /// orders inside a branch are sorted by English name.
    func orderTree() -> TreeNode? {
        guard let root = taxa[group.id] else { return nil }
        let nodes = taxa.values.filter { $0.rank != "family" }
        let children = Dictionary(grouping: nodes, by: \.parentID)

        func build(_ t: HigherTaxon) -> TreeNode {
            let kids = (children[t.id] ?? []).sorted { a, b in
                let aLeaf = a.rank == "order", bLeaf = b.rank == "order"
                if aLeaf && bLeaf { return a.displayName < b.displayName }
                if aLeaf != bLeaf { return aLeaf }         // a lone order before a sub-branch
                return a.id < b.id
            }
            return TreeNode(taxon: t, children: kids.map(build))
        }
        return build(root)
    }

    /// Re-download everything (e.g. to pick up new names or photos).
    func download() async {
        state = .loading(done: 0, total: 0)
        do {
            // 1. Family and order names, so each species can say "Felidae · Carnivora".
            let families = try await client.allTaxa(within: group.id, rank: "family")
            let orders = try await client.allTaxa(within: group.id, rank: "order")
            let familyNames = Dictionary(uniqueKeysWithValues: families.map { ($0.id, $0.name) })
            let orderNames = Dictionary(uniqueKeysWithValues: orders.map { ($0.id, $0.name) })

            // 2. Every species, page by page.
            let taxa = try await client.allTaxa(within: group.id, rank: "species") { done, total in
                Task { @MainActor in self.state = .loading(done: done, total: total) }
            }

            // 3. Convert iNaturalist's format into our Species model.
            let list = taxa.map { t -> Species in
                let ancestors = t.ancestorIds ?? []
                return Species(
                    id: t.id,
                    scientificName: t.name,
                    commonName: t.preferredCommonName,
                    family: ancestors.lazy.compactMap { familyNames[$0] }.first,
                    order: ancestors.lazy.compactMap { orderNames[$0] }.first,
                    observationsCount: t.observationsCount ?? 0,
                    photoSquareURL: t.defaultPhoto?.squareUrl.flatMap(URL.init(string:)),
                    photoMediumURL: t.defaultPhoto?.mediumUrl.flatMap(URL.init(string:)),
                    photoAttribution: t.defaultPhoto?.attribution,
                    wikipediaURL: t.wikipediaUrl.flatMap(URL.init(string:)),
                    iucn: t.conservationStatus?.iucn,
                    extinct: t.extinct
                )
            }
            Storage.save(list, to: cacheName)
            try? FileManager.default.removeItem(at: Storage.file(oldCacheName))
            apply(list)
            await loadTaxonomy(forceDownload: true)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func apply(_ list: [Species]) {
        // Only living wild species can be ticked off: drop fossils (cave bear, woolly rhino…)
        // and ourselves (Homo sapiens). They stay in the saved file, just not in the app.
        let living = list.filter { !($0.extinct ?? false) && $0.status != .extinct && $0.scientificName != "Homo sapiens" }
        // Most-observed first: lions and red foxes before obscure shrews.
        species = living.sorted { $0.observationsCount > $1.observationsCount }
        byID = Dictionary(uniqueKeysWithValues: living.map { ($0.id, $0) })
        state = .loaded
    }

    /// Search by common or scientific name.
    func search(_ text: String, limit: Int = 50) -> [Species] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return Array(species.prefix(limit)) }
        return Array(species.lazy.filter {
            $0.scientificName.localizedCaseInsensitiveContains(q)
            || ($0.commonName?.localizedCaseInsensitiveContains(q) ?? false)
        }.prefix(limit))
    }
}
