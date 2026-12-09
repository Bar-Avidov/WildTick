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
    /// Which group's species it's made of.
    var group: SpeciesGroup = .mammals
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
            return store.species(in: group)
                .filter { wanted.contains($0.family ?? "") && !exclude.contains($0.scientificName) }
                .map { ChecklistItem(id: String($0.id), name: $0.displayName, detail: $0.scientificName, species: [$0]) }
        case .slots(let slots):
            let byName = Dictionary(store.species(in: group).map { ($0.scientificName, $0) }, uniquingKeysWith: { a, _ in a })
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

        // MARK: Birds
        Checklist(id: "owls", title: "Owls", subtitle: "Every owl and barn owl on Earth", emoji: "🦉",
                  rule: .families(["Strigidae", "Tytonidae"]), group: .birds),
        Checklist(id: "giant-raptors", title: "Giant Raptors", subtitle: "The mightiest eagles, vultures and condors", emoji: "🦅",
                  rule: .slots([
                      .init(name: "Harpy Eagle", scientificNames: ["Harpia harpyja"]),
                      .init(name: "Philippine Eagle", scientificNames: ["Pithecophaga jefferyi"]),
                      .init(name: "Steller's Sea-Eagle", scientificNames: ["Haliaeetus pelagicus"]),
                      .init(name: "Martial Eagle", scientificNames: ["Polemaetus bellicosus"]),
                      .init(name: "Crowned Eagle", scientificNames: ["Stephanoaetus coronatus"]),
                      .init(name: "Golden Eagle", scientificNames: ["Aquila chrysaetos"]),
                      .init(name: "Bald Eagle", scientificNames: ["Haliaeetus leucocephalus"]),
                      .init(name: "Bearded Vulture", scientificNames: ["Gypaetus barbatus"]),
                      .init(name: "Andean Condor", scientificNames: ["Vultur gryphus"]),
                      .init(name: "California Condor", scientificNames: ["Gymnogyps californianus"]),
                      .init(name: "Secretarybird", scientificNames: ["Sagittarius serpentarius"]),
                  ]), group: .birds),
        Checklist(id: "kingfishers", title: "Kingfishers", subtitle: "Kingfishers and kookaburras", emoji: "🐦",
                  rule: .families(["Alcedinidae"]), group: .birds),
        Checklist(id: "bee-eaters-rollers", title: "Bee-eaters & Rollers", subtitle: "The most colourful birds of the savanna", emoji: "🌈",
                  rule: .families(["Meropidae", "Coraciidae"]), group: .birds),
        Checklist(id: "hornbills", title: "Hornbills", subtitle: "From ground hornbills to great hornbills", emoji: "🐦‍⬛",
                  rule: .families(["Bucerotidae", "Bucorvidae"]), group: .birds),
        Checklist(id: "birds-of-paradise", title: "Birds of Paradise", subtitle: "New Guinea's dancers", emoji: "🪶",
                  rule: .families(["Paradisaeidae"]), group: .birds),
        Checklist(id: "toucans", title: "Toucans", subtitle: "Toucans, aracaris and toucanets", emoji: "🦜",
                  rule: .families(["Ramphastidae"]), group: .birds),
        Checklist(id: "trogons", title: "Trogons & Quetzals", subtitle: "Jewels of the tropical forest", emoji: "💚",
                  rule: .families(["Trogonidae"]), group: .birds),
        Checklist(id: "pittas", title: "Pittas", subtitle: "Shy, dazzling ground birds", emoji: "💎",
                  rule: .families(["Pittidae"]), group: .birds),
        Checklist(id: "penguins", title: "Penguins", subtitle: "All the world's penguins", emoji: "🐧",
                  rule: .families(["Spheniscidae"]), group: .birds),
        Checklist(id: "flamingos", title: "Flamingos", subtitle: "All six flamingos", emoji: "🦩",
                  rule: .families(["Phoenicopteridae"]), group: .birds),
        Checklist(id: "cranes", title: "Cranes", subtitle: "Dancing cranes of the world", emoji: "🕊️",
                  rule: .families(["Gruidae"]), group: .birds),
        Checklist(id: "storks", title: "Storks", subtitle: "Marabou, saddle-bill, jabiru and more", emoji: "🪿",
                  rule: .families(["Ciconiidae"]), group: .birds),
        Checklist(id: "ratites", title: "Ostriches, Emus & Kiwis", subtitle: "The great flightless birds", emoji: "🦤",
                  rule: .families(["Struthionidae", "Casuariidae", "Dromaiidae", "Rheidae", "Apterygidae"]), group: .birds),

        // MARK: Reptiles
        Checklist(id: "reptile-giants", title: "Reptile Giants", subtitle: "The biggest lizards, snakes, crocs and turtles", emoji: "🦖",
                  rule: .slots([
                      .init(name: "Komodo Dragon", scientificNames: ["Varanus komodoensis"]),
                      .init(name: "Saltwater Crocodile", scientificNames: ["Crocodylus porosus"]),
                      .init(name: "Nile Crocodile", scientificNames: ["Crocodylus niloticus"]),
                      .init(name: "Gharial", scientificNames: ["Gavialis gangeticus"]),
                      .init(name: "Green Anaconda", scientificNames: ["Eunectes murinus"]),
                      .init(name: "Reticulated Python", scientificNames: ["Malayopython reticulatus"]),
                      .init(name: "King Cobra", scientificNames: ["Ophiophagus hannah"]),
                      .init(name: "Leatherback Sea Turtle", scientificNames: ["Dermochelys coriacea"]),
                      .init(name: "Giant Tortoise", scientificNames: ["Chelonoidis niger", "Aldabrachelys gigantea"]),
                  ]), group: .reptiles),
        Checklist(id: "crocodilians", title: "Crocodiles & Alligators", subtitle: "Every crocodile, alligator, caiman and gharial", emoji: "🐊",
                  rule: .families(["Crocodylidae", "Alligatoridae", "Gavialidae"]), group: .reptiles),
        Checklist(id: "sea-turtles", title: "Sea Turtles", subtitle: "All seven sea turtles", emoji: "🐢",
                  rule: .families(["Cheloniidae", "Dermochelyidae"]), group: .reptiles),
        Checklist(id: "tortoises", title: "Tortoises", subtitle: "Land tortoises, from tiny to giant", emoji: "🐢",
                  rule: .families(["Testudinidae"]), group: .reptiles),
        Checklist(id: "chameleons", title: "Chameleons", subtitle: "Madagascar, Africa and beyond", emoji: "🦎",
                  rule: .families(["Chamaeleonidae"]), group: .reptiles),
        Checklist(id: "monitors", title: "Monitor Lizards", subtitle: "Komodo dragon and its relatives", emoji: "🦎",
                  rule: .families(["Varanidae"]), group: .reptiles),
        Checklist(id: "pythons-boas", title: "Pythons & Boas", subtitle: "The great constrictors", emoji: "🐍",
                  rule: .families(["Pythonidae", "Boidae"]), group: .reptiles),

        // MARK: Amphibians
        Checklist(id: "poison-frogs", title: "Poison Dart Frogs", subtitle: "Tiny, bright and toxic", emoji: "🐸",
                  rule: .families(["Dendrobatidae"]), group: .amphibians),
        Checklist(id: "glass-frogs", title: "Glass Frogs", subtitle: "See-through frogs of the Neotropics", emoji: "🔍",
                  rule: .families(["Centrolenidae"]), group: .amphibians),
        Checklist(id: "giant-salamanders", title: "Giant Salamanders", subtitle: "Hellbender and the Asian giants", emoji: "🦎",
                  rule: .families(["Cryptobranchidae"]), group: .amphibians),
        Checklist(id: "horned-frogs", title: "Horned Frogs", subtitle: "The big-mouthed 'Pac-Man' frogs", emoji: "🐸",
                  rule: .families(["Ceratophryidae"]), group: .amphibians),
        Checklist(id: "newts", title: "Newts & True Salamanders", subtitle: "Fire salamanders, crested newts and more", emoji: "🔥",
                  rule: .families(["Salamandridae"]), group: .amphibians),
    ]
}
