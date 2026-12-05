import Foundation
import Observation

/// Holds the species lists for every group (Mammals, Birds, Reptiles).
/// One group is "current" — the one the screens show; switch it from the toolbar.
/// Each group is downloaded from iNaturalist the first time it's opened (~1 min) and saved,
/// so later launches read it instantly, offline too. Groups you've downloaded are always
/// loaded, so your Journal and maps can show every sighting, whatever the current group.
@MainActor @Observable
final class SpeciesStore {
    enum LoadState: Equatable {
        case idle
        case loading(done: Int, total: Int)
        case loaded
        case failed(String)
    }

    /// Everything about one group.
    private struct GroupData {
        var species: [Species] = []
        var ids: Set<Int> = []
        var taxa: [Int: HigherTaxon] = [:]
        var taxaByLatin: [String: HigherTaxon] = [:]
        var orderRank: [String: Int] = [:]
        var state: LoadState = .idle
    }

    private var data: [Int: GroupData] = [:]
    /// The group the screens show. Remembered between launches.
    private(set) var group: SpeciesGroup
    /// Every species of every loaded group, by id (sightings can be of any group).
    private(set) var byID: [Int: Species] = [:]
    private let client = INaturalistClient()

    init(group: SpeciesGroup = .mammals) {
        let saved = UserDefaults.standard.integer(forKey: "currentGroup")
        self.group = SpeciesGroup.with(id: saved) ?? group
    }

    // MARK: - The current group

    /// Most-observed first.
    var species: [Species] { data[group.id]?.species ?? [] }
    var state: LoadState { data[group.id]?.state ?? .idle }
    /// Orders, families and the bigger branches above them, by id.
    var taxa: [Int: HigherTaxon] { data[group.id]?.taxa ?? [:] }
    /// Latin order name → its position in the Tree (top to bottom). Used by the "Taxonomic" sort.
    var orderRank: [String: Int] { data[group.id]?.orderRank ?? [:] }

    /// Species of any loaded group (e.g. the checklists, which are about mammals).
    func species(in g: SpeciesGroup) -> [Species] { data[g.id]?.species ?? [] }

    /// Is this species in the current group?
    func isCurrent(_ id: Int) -> Bool { data[group.id]?.ids.contains(id) ?? false }
    /// Of these species, the ones in the current group (e.g. your seen mammals).
    func inCurrentGroup(_ ids: Set<Int>) -> Set<Int> { ids.intersection(data[group.id]?.ids ?? []) }
    func isLoaded(_ g: SpeciesGroup) -> Bool { data[g.id]?.state == .loaded }

    /// All orders present (Latin names), sorted by their English name — for filter menus.
    var orders: [String] {
        Array(Set(species.compactMap(\.order)))
            .sorted { (english($0) ?? $0) < (english($1) ?? $1) }
    }

    /// English name for a Latin order/family name, if iNaturalist has one.
    func english(_ latin: String?) -> String? {
        guard let latin else { return nil }
        if let name = data[group.id]?.taxaByLatin[latin]?.commonName { return name }
        return data.values.lazy.compactMap { $0.taxaByLatin[latin]?.commonName }.first
    }

    /// Switch the screens to another group; downloads it the first time.
    func select(_ g: SpeciesGroup) {
        guard g != group else { return }
        group = g
        UserDefaults.standard.set(g.id, forKey: "currentGroup")
        Task { await ensureLoaded(g) }
    }

    // MARK: - Loading

    /// At launch: every group saved on disk, then the current one (downloading it if needed).
    func load() async {
        for g in SpeciesGroup.all where g != group {
            if let cached = Storage.load([Species].self, from: cacheName(g)), !cached.isEmpty {
                apply(cached, to: g)
                loadTaxonomyFromDisk(g)
            }
        }
        await ensureLoaded(group)
    }

    private func ensureLoaded(_ g: SpeciesGroup) async {
        switch data[g.id]?.state ?? .idle {
        case .loaded, .loading: return
        default: break
        }
        if let cached = Storage.load([Species].self, from: cacheName(g)), !cached.isEmpty {
            apply(cached, to: g)
            if !loadTaxonomyFromDisk(g) { await downloadTaxonomy(g) }
        } else {
            await download(g)
        }
    }

    /// "v2" added conservation status; an older saved list is ignored and re-downloaded once.
    private func cacheName(_ g: SpeciesGroup) -> String { "species-v2-\(g.id).json" }
    private func taxonomyCacheName(_ g: SpeciesGroup) -> String { "taxonomy-\(g.id).json" }

    // MARK: - Taxonomy (English names + tree)

    @discardableResult
    private func loadTaxonomyFromDisk(_ g: SpeciesGroup) -> Bool {
        guard let cached = Storage.load([HigherTaxon].self, from: taxonomyCacheName(g)), !cached.isEmpty else { return false }
        applyTaxonomy(cached, to: g)
        return true
    }

    /// Re-download the current group's order names and tree (Tree screen's "Try again").
    func loadTaxonomy(forceDownload: Bool = true) async { await downloadTaxonomy(group) }

    /// 3 small requests to iNaturalist (~1 second).
    private func downloadTaxonomy(_ g: SpeciesGroup) async {
        do {
            let orders = try await client.allTaxa(within: g.id, rank: "order")
            let families = try await client.allTaxa(within: g.id, rank: "family")

            // The branches between the group (e.g. "Mammals") and each order (Theria, Afrotheria…).
            var cladeIDs: Set<Int> = [g.id]
            for o in orders {
                let a = o.ancestorIds ?? []
                if let i = a.firstIndex(of: g.id) {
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
                    parentID: t.id == g.id ? nil : ancestors.last(where: known.contains)
                )
            }
            Storage.save(list, to: taxonomyCacheName(g))
            applyTaxonomy(list, to: g)
        } catch {
            print("WildTick: couldn't load taxonomy: \(error)")   // app still works with Latin names
        }
    }

    private func applyTaxonomy(_ list: [HigherTaxon], to g: SpeciesGroup) {
        var d = data[g.id] ?? GroupData()
        d.taxa = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        d.taxaByLatin = Dictionary(list.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        data[g.id] = d
        let leaves = orderTree(for: g)?.leaves ?? []
        data[g.id]?.orderRank = Dictionary(leaves.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// The tree from the current group down to its orders. Families are left out.
    /// Branches are kept in iNaturalist's id order, which happens to be the textbook
    /// order (Prototheria before Theria, Afrotheria → Xenarthra → Euarchontoglires → Laurasiatheria);
    /// orders inside a branch are sorted by English name.
    func orderTree() -> TreeNode? { orderTree(for: group) }

    private func orderTree(for g: SpeciesGroup) -> TreeNode? {
        let taxa = data[g.id]?.taxa ?? [:]
        guard let root = taxa[g.id] else { return nil }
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

    // MARK: - Species download

    /// Re-download the current group (e.g. to pick up new names or photos).
    func download() async { await download(group) }

    private func download(_ g: SpeciesGroup) async {
        setState(.loading(done: 0, total: 0), for: g)
        do {
            // 1. Family and order names, so each species can say "Felidae · Carnivora".
            let families = try await client.allTaxa(within: g.id, rank: "family")
            let orders = try await client.allTaxa(within: g.id, rank: "order")
            let familyNames = Dictionary(uniqueKeysWithValues: families.map { ($0.id, $0.name) })
            let orderNames = Dictionary(uniqueKeysWithValues: orders.map { ($0.id, $0.name) })

            // 2. Every species, page by page.
            let taxa = try await client.allTaxa(within: g.id, rank: "species") { done, total in
                Task { @MainActor in self.setState(.loading(done: done, total: total), for: g) }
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
            Storage.save(list, to: cacheName(g))
            try? FileManager.default.removeItem(at: Storage.file("species-\(g.id).json"))   // pre-v2 copy
            apply(list, to: g)
            await downloadTaxonomy(g)
        } catch {
            setState(.failed(error.localizedDescription), for: g)
        }
    }

    private func setState(_ state: LoadState, for g: SpeciesGroup) {
        var d = data[g.id] ?? GroupData()
        d.state = state
        data[g.id] = d
    }

    private func apply(_ list: [Species], to g: SpeciesGroup) {
        // Only living wild species can be ticked off: drop fossils (cave bear, dodo…)
        // and ourselves (Homo sapiens). They stay in the saved file, just not in the app.
        let living = list
            .filter { !($0.extinct ?? false) && $0.status != .extinct && $0.scientificName != "Homo sapiens" }
            .map { s -> Species in var s = s; s.groupID = g.id; return s }
        var d = data[g.id] ?? GroupData()
        // Most-observed first: lions and red foxes before obscure shrews.
        d.species = living.sorted { $0.observationsCount > $1.observationsCount }
        d.ids = Set(living.map(\.id))
        d.state = .loaded
        data[g.id] = d
        for s in living { byID[s.id] = s }
    }

    // MARK: - Search

    /// Search the current group by common or scientific name.
    func search(_ text: String, limit: Int = 50) -> [Species] {
        Self.search(species, text, limit: limit)
    }

    /// Search every loaded group (for logging a day out: a leopard and a hornbill on the same day).
    func searchAll(_ text: String, limit: Int = 50) -> [Species] {
        let current = search(text, limit: limit)
        guard current.count < limit else { return current }
        let others = data.filter { $0.key != group.id }.values.flatMap { Self.search($0.species, text, limit: limit) }
            .sorted { $0.observationsCount > $1.observationsCount }
        return Array((current + others).prefix(limit))
    }

    private static func search(_ list: [Species], _ text: String, limit: Int) -> [Species] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return Array(list.prefix(limit)) }
        return Array(list.lazy.filter {
            $0.scientificName.localizedCaseInsensitiveContains(q)
            || ($0.commonName?.localizedCaseInsensitiveContains(q) ?? false)
        }.prefix(limit))
    }
}
