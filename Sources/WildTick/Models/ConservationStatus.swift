import SwiftUI

/// IUCN Red List categories, numbered the way iNaturalist numbers them.
/// (Least Concern isn't included: iNaturalist only sends a status for Near Threatened and worse.)
enum ConservationStatus: Int, CaseIterable, Comparable {
    case dataDeficient = 5
    case nearThreatened = 20
    case vulnerable = 30
    case endangered = 40
    case criticallyEndangered = 50
    case extinctInWild = 60
    case extinct = 70

    var code: String {
        switch self {
        case .dataDeficient: "DD"
        case .nearThreatened: "NT"
        case .vulnerable: "VU"
        case .endangered: "EN"
        case .criticallyEndangered: "CR"
        case .extinctInWild: "EW"
        case .extinct: "EX"
        }
    }

    var name: String {
        switch self {
        case .dataDeficient: "Data Deficient"
        case .nearThreatened: "Near Threatened"
        case .vulnerable: "Vulnerable"
        case .endangered: "Endangered"
        case .criticallyEndangered: "Critically Endangered"
        case .extinctInWild: "Extinct in the Wild"
        case .extinct: "Extinct"
        }
    }

    /// The standard Red List colours, roughly.
    var color: Color {
        switch self {
        case .dataDeficient: .gray
        case .nearThreatened: Color(red: 0.80, green: 0.75, blue: 0.10)
        case .vulnerable: .orange
        case .endangered: .red
        case .criticallyEndangered: Color(red: 0.70, green: 0.0, blue: 0.0)
        case .extinctInWild: .purple
        case .extinct: .black
        }
    }

    /// Vulnerable, Endangered or Critically Endangered — what the "Threatened" filter shows.
    var isThreatened: Bool { (30...50).contains(rawValue) }

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// A small coloured "EN" pill, with the full name on hover.
struct StatusBadge: View {
    let status: ConservationStatus
    var long = false

    var body: some View {
        Text(long ? "\(status.code) · \(status.name)" : status.code)
            .font(long ? .callout.weight(.semibold) : .caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, long ? 8 : 5)
            .padding(.vertical, long ? 3 : 1)
            .background(status.color, in: Capsule())
            .help("IUCN Red List: \(status.name)")
    }
}
