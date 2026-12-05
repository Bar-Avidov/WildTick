import Foundation

/// A group above species level: an order (Carnivora), a family (Felidae),
/// or a bigger branch of the tree (Placentalia, Laurasiatheria…).
/// Gives us English names and the shape of the tree.
struct HigherTaxon: Codable, Identifiable, Hashable {
    let id: Int
    let rank: String          // "class", "subclass", "infraclass", "superorder", "order", "family"
    let name: String          // Latin, e.g. "Chiroptera"
    let commonName: String?   // English, e.g. "Bats"
    /// The group directly above this one in the tree (nil for the top, e.g. Mammalia).
    let parentID: Int?

    var displayName: String { commonName ?? name }
}

/// One node of the order tree, ready to draw.
struct TreeNode: Identifiable {
    let taxon: HigherTaxon
    var children: [TreeNode]

    var id: Int { taxon.id }
    var isLeaf: Bool { children.isEmpty }
    /// All orders (leaves) under this node.
    var leaves: [HigherTaxon] { isLeaf ? [taxon] : children.flatMap(\.leaves) }
}
