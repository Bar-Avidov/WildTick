import SwiftUI

/// "About": the opening paragraph of the species' Wikipedia article.
/// Shows ~5 lines with "More" to expand, and a link to the full article.
struct AboutSection: View {
    let species: Species
    @Environment(WikiStore.self) private var wikiStore
    @State private var expanded = false

    var body: some View {
        Group {
            if let text = wikiStore.summaries[species.id], !text.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("About").font(.headline)
                    Text(LocalizedStringKey(text))   // markdown: keeps bold/italic names
                        .lineLimit(expanded ? nil : 5)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        Button(expanded ? "Less" : "More") { expanded.toggle() }
                            .buttonStyle(.link)
                        if let url = species.wikipediaURL {
                            Link("Read on Wikipedia ↗", destination: url).font(.callout)
                        }
                    }
                    .font(.callout)
                }
                .frame(maxWidth: 700, alignment: .leading)
            }
        }
        .task(id: species.id) { await wikiStore.load(species.id) }
    }
}
