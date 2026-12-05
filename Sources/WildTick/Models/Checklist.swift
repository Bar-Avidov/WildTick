import Foundation

/// A themed list to tick through, like "Big Five" or "Bears of the World".
/// Two kinds:
///  - `.families`: every living species in some families (e.g. all cats = Felidae)
///  - `.slots`: hand-picked entries where any of several species counts
///    (e.g. Big Five "Rhinoceros" = White OR Black Rhino)
struct Checklist: Identifiable {
    struct Slot {
        let name: String
        let scientificNames: [String]
    }

    enum Rule {
        case families([String])
        case slots([Slot])
    }

    let id: String
    let title: String
    let subtitle: String
    let emoji: String
    let rule: Rule
    var exclude: Set<String> = []   // scientific names to leave out (domestic animals)
}

/// One tickable entry of a checklist.
struct ChecklistItem: Identifiable {
    let id: String
    let name: String
    let detail: String?
    /// Seeing any of these ticks the entry.
    let species: [Species]
}

extension Checklist {
    /// Turns the rule into concrete entries, using the downloaded species list
    /// (so extinct species and humans are already excluded).
    @MainActor func items(in store: SpeciesStore) -> [ChecklistItem] {
        switch rule {
        case .families(let families):
            let wanted = Set(families)
            return store.species(in: .mammals)
                .filter { wanted.contains($0.family ?? "") && !exclude.contains($0.scientificName) }
                .map { ChecklistItem(id: String($0.id), name: $0.displayName, detail: $0.scientificName, species: [$0]) }
        case .slots(let slots):
            let byName = Dictionary(store.species(in: .mammals).map { ($0.scientificName, $0) }, uniquingKeysWith: { a, _ in a })
            return slots.map { slot in
                let options = slot.scientificNames.compactMap { byName[$0] }
                let detail = options.count > 1
                    ? options.map(\.displayName).joined(separator: " or ")
                    : options.first?.scientificName
                return ChecklistItem(id: slot.name, name: slot.name, detail: detail, species: options)
            }
        }
    }

    // MARK: - The lists

    static let all: [Checklist] = [
        Checklist(id: "big-five", title: "Big Five", subtitle: "Africa's classic safari five", emoji: "🦁",
                  rule: .slots([
                    Slot(name: "Lion", scientificNames: ["Panthera leo"]),
                    Slot(name: "Leopard", scientificNames: ["Panthera pardus"]),
                    Slot(name: "African Elephant", scientificNames: ["Loxodonta africana", "Loxodonta cyclotis"]),
                    Slot(name: "Cape Buffalo", scientificNames: ["Syncerus caffer"]),
                    Slot(name: "Rhinoceros", scientificNames: ["Ceratotherium simum", "Diceros bicornis"]),
                  ])),
        Checklist(id: "big-cats", title: "Big Cats", subtitle: "The great roaring cats and their big cousins", emoji: "🐯",
                  rule: .slots([
                    Slot(name: "Lion", scientificNames: ["Panthera leo"]),
                    Slot(name: "Tiger", scientificNames: ["Panthera tigris"]),
                    Slot(name: "Leopard", scientificNames: ["Panthera pardus"]),
                    Slot(name: "Jaguar", scientificNames: ["Panthera onca"]),
                    Slot(name: "Snow Leopard", scientificNames: ["Panthera uncia"]),
                    Slot(name: "Cheetah", scientificNames: ["Acinonyx jubatus"]),
                    Slot(name: "Puma", scientificNames: ["Puma concolor"]),
                    Slot(name: "Clouded Leopard", scientificNames: ["Neofelis nebulosa", "Neofelis diardi"]),
                  ])),
        Checklist(id: "wild-cats", title: "Wild Cats", subtitle: "Every wild cat species on Earth", emoji: "🐆",
                  rule: .families(["Felidae"]), exclude: ["Felis catus"]),
        Checklist(id: "bears", title: "Bears", subtitle: "All the world's bears", emoji: "🐻",
                  rule: .families(["Ursidae"])),
        Checklist(id: "canids", title: "Wolves, Dogs & Foxes", subtitle: "The wild dog family", emoji: "🦊",
                  rule: .families(["Canidae"]), exclude: ["Canis familiaris"]),
        Checklist(id: "deer", title: "Deer", subtitle: "From moose to mouse-deer's cousins", emoji: "🦌",
                  rule: .families(["Cervidae"])),
        Checklist(id: "great-apes", title: "Great Apes", subtitle: "Chimpanzees, bonobos, gorillas and orangutans", emoji: "🦍",
                  rule: .families(["Hominidae"])),
        Checklist(id: "lemurs", title: "Lemurs", subtitle: "Madagascar's own primates", emoji: "🐒",
                  rule: .families(["Lemuridae", "Indriidae", "Cheirogaleidae", "Lepilemuridae", "Daubentoniidae"])),
        Checklist(id: "cetaceans", title: "Whales & Dolphins", subtitle: "Every cetacean in the seas and rivers", emoji: "🐋",
                  rule: .families(["Balaenidae", "Balaenopteridae", "Eschrichtiidae", "Neobalaenidae", "Delphinidae",
                                   "Phocoenidae", "Monodontidae", "Physeteridae", "Kogiidae", "Ziphiidae",
                                   "Platanistidae", "Iniidae", "Pontoporiidae", "Lipotidae"])),
        Checklist(id: "pinnipeds", title: "Seals, Sea Lions & Walrus", subtitle: "All the pinnipeds", emoji: "🦭",
                  rule: .families(["Phocidae", "Otariidae", "Odobenidae"])),
        Checklist(id: "rhinos", title: "Rhinos", subtitle: "All five living rhinoceros species", emoji: "🦏",
                  rule: .families(["Rhinocerotidae"])),
        Checklist(id: "hyenas", title: "Hyenas", subtitle: "Spotted, striped, brown — and the aardwolf", emoji: "🐾",
                  rule: .families(["Hyaenidae"])),
        Checklist(id: "pangolins", title: "Pangolins", subtitle: "The world's most trafficked mammals", emoji: "🐾",
                  rule: .families(["Manidae"])),
    ]
}
