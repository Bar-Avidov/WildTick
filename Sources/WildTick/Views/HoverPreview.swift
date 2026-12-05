import SwiftUI

/// Rest the mouse on a small photo for a moment → a big version pops up beside it,
/// with the names and photo credit. Handy for comparing with your own photos.
/// Uses the 500-px "medium" photo, downloaded only when you hover.
struct HoverPreview: ViewModifier {
    let url: URL?
    let title: String
    var subtitle: String? = nil
    var credit: String? = nil

    @State private var hovering = false
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                hovering = inside
                if inside {
                    // Short wait, so sweeping the mouse down a list doesn't flash every photo.
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        if hovering { shown = true }
                    }
                } else {
                    shown = false
                }
            }
            .popover(isPresented: $shown, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 6) {
                    PhotoFrame(url: url, width: 420, height: 315, cornerRadius: 8)
                    Text(title).font(.headline)
                    if let subtitle { Text(subtitle).italic().foregroundStyle(.secondary) }
                    if let credit, !credit.isEmpty {
                        Text(credit).font(.caption2).foregroundStyle(.tertiary).lineLimit(2)
                    }
                }
                .padding(12)
                .frame(width: 444)
            }
    }
}

extension View {
    /// Big photo of the species on hover.
    func photoPreview(_ species: Species?) -> some View {
        modifier(HoverPreview(url: species?.photoURL(.medium), title: species?.displayName ?? "",
                              subtitle: species?.scientificName, credit: species?.photoAttribution))
    }

    /// Big version of any iNaturalist photo on hover (e.g. someone's sighting).
    func photoPreview(url: URL?, title: String, subtitle: String? = nil) -> some View {
        let medium = url.flatMap { URL(string: $0.absoluteString
            .replacingOccurrences(of: "/small.", with: "/medium.")
            .replacingOccurrences(of: "/square.", with: "/medium.")) }
        return modifier(HoverPreview(url: medium, title: title, subtitle: subtitle))
    }
}
