import SwiftUI

/// "About": the opening paragraph of the species' Wikipedia article, and the article's
/// range map picture. Shows ~5 lines with "More" to expand, and a link to the full article.
/// If the article is about a different scientific name (names change: iNaturalist's
/// "Gray Brocket" links to the article on Mazama gouazoubira), a note says so — and which
/// species iNaturalist files that name under today.
struct AboutSection: View {
    let species: Species
    @Environment(WikiStore.self) private var wikiStore
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(AppNavigation.self) private var nav
    @State private var expanded = false
    @State private var bigMap = false

    var body: some View {
        Group {
            if let text = wikiStore.summaries[species.id], !text.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("About").font(.headline)
                    if let other = otherName(in: text) { nameNote(other) }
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
                    rangeMap(articleName: otherName(in: text))
                }
                .frame(maxWidth: 700, alignment: .leading)
            }
        }
        .task(id: species.id) {
            await wikiStore.load(species.id)
            if let text = wikiStore.summaries[species.id], let other = otherName(in: text) {
                await wikiStore.resolve(other)
            }
            if wikiStore.summaries[species.id]?.isEmpty == false {
                await wikiStore.loadRangeMap(species.id, article: species.wikipediaURL)
            }
        }
    }

    // MARK: - Different name

    /// The article's scientific name, if it isn't this species' name (genus + species compared).
    private func otherName(in text: String) -> String? {
        guard let name = WikiStore.articleName(in: text) else { return nil }
        let a = name.split(separator: " ").prefix(2).joined(separator: " ").lowercased()
        let b = species.scientificName.split(separator: " ").prefix(2).joined(separator: " ").lowercased()
        return a == b ? nil : name
    }

    @ViewBuilder private func nameNote(_ other: String) -> some View {
        let current = wikiStore.currentNames[other]
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                if let current, current.id == species.id {
                    Text("This article uses an older name, *\(other)*, for this species.")
                } else {
                    Text("This article is about *\(other)*, not *\(species.scientificName)*. Names have changed, so the text and range map below may describe a different species.")
                    if let current {
                        HStack(spacing: 6) {
                            Text("iNaturalist now files *\(other)* under **\(current.common ?? current.name)** (*\(current.name)*).")
                            if speciesStore.byID[current.id] != nil {
                                Button("Open it") {
                                    nav.cameFromExplore = false
                                    nav.show(species: current.id)
                                }
                                .buttonStyle(.link)
                            }
                        }
                    }
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Range map picture

    @ViewBuilder private func rangeMap(articleName: String?) -> some View {
        if let map = wikiStore.rangeMaps[species.id], let s = map.imageURL, let url = URL(string: s) {
            VStack(alignment: .leading, spacing: 4) {
                Text(articleName.map { "Range map on Wikipedia (for *\($0)*)" } ?? "Range map on Wikipedia")
                    .font(.subheadline.weight(.semibold))
                Button { bigMap = true } label: {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        RoundedRectangle(cornerRadius: 8).fill(.quaternary).overlay(ProgressView().controlSize(.small))
                            .frame(height: 200)
                    }
                    .frame(maxWidth: 360, maxHeight: 300, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help("Click for a bigger map")
                if !map.caption.isEmpty {
                    Text(map.caption).font(.caption).foregroundStyle(.secondary)
                }
                credit(map)
            }
            .padding(.top, 4)
            .sheet(isPresented: $bigMap) {
                VStack(spacing: 8) {
                    AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                    if !map.caption.isEmpty { Text(map.caption).font(.callout) }
                    credit(map)
                    Button("Close") { bigMap = false }.keyboardShortcut(.cancelAction)
                }
                .padding(16)
                .fitAboveDock(width: 820, idealHeight: 820)
            }
        }
    }

    @ViewBuilder private func credit(_ map: WikiStore.RangeMap) -> some View {
        if let page = map.pageURL.flatMap(URL.init(string:)) {
            Link("Map: \(map.credit.isEmpty ? "Wikimedia Commons" : map.credit) ↗", destination: page)
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }
}
