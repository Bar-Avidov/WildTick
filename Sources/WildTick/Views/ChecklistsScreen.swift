import SwiftUI

/// Themed checklists: a grid of cards with progress; click one to see its entries.
struct ChecklistsScreen: View {
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @State private var openChecklistID: String?

    var body: some View {
        let seen = sightingStore.seenSpeciesIDs
        ScrollView {
            if let id = openChecklistID, let checklist = Checklist.all.first(where: { $0.id == id }) {
                ChecklistDetail(checklist: checklist, items: checklist.items(in: speciesStore), seen: seen) {
                    openChecklistID = nil
                }
                .padding(24)
            } else {
                overview(seen: seen).padding(24)
            }
        }
        .navigationTitle("Checklists")
    }

    private func overview(seen: Set<Int>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Checklists").font(.title.bold())
            Text("Themed lists to complete. Click a list to see what's left.")
                .foregroundStyle(.secondary)
            // One section per group, the group chosen in the toolbar first.
            let groups = [speciesStore.group] + SpeciesGroup.all.filter { $0 != speciesStore.group }
            ForEach(groups) { group in
                let lists = Checklist.all.filter { $0.group == group }
                if !lists.isEmpty {
                    Label(group.name, systemImage: group.symbol).font(.title3.bold()).padding(.top, 8)
                    if !speciesStore.isLoaded(group) {
                        Text("Open \(group.name) once (toolbar switch) to download them — then these lists fill in.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 16)], spacing: 16) {
                        ForEach(lists) { checklist in
                            let items = checklist.items(in: speciesStore)
                            let done = items.filter { $0.isSeen(seen) }.count
                            Button { openChecklistID = checklist.id } label: {
                                ChecklistCard(checklist: checklist, done: done, total: items.count)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

extension ChecklistItem {
    func isSeen(_ seen: Set<Int>) -> Bool { species.contains { seen.contains($0.id) } }
}

/// A card on the overview: emoji, title, subtitle, "3 / 5" and a bar. Gold when complete.
struct ChecklistCard: View {
    let checklist: Checklist
    let done: Int
    let total: Int

    var body: some View {
        let complete = total > 0 && done == total
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(checklist.emoji).font(.system(size: 40))
                Spacer()
                if complete {
                    Label("Complete", systemImage: "trophy.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.orange, in: Capsule())
                }
            }
            Text(checklist.title).font(.title3.bold())
            Text(checklist.subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            Spacer(minLength: 0)
            HStack {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                    .tint(complete ? .orange : .green)
                Text("\(done) / \(total)").font(.callout.monospacedDigit().weight(.semibold))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(complete ? Color.orange : .clear, lineWidth: 2))
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// One checklist opened: header with progress, then a grid of photo cards.
/// Seen entries get a green tick; unseen ones are slightly faded. Click to open the species.
struct ChecklistDetail: View {
    let checklist: Checklist
    let items: [ChecklistItem]
    let seen: Set<Int>
    let back: () -> Void
    @Environment(AppNavigation.self) private var nav

    var body: some View {
        let done = items.filter { $0.isSeen(seen) }.count
        VStack(alignment: .leading, spacing: 16) {
            Button(action: back) { Label("All checklists", systemImage: "chevron.left") }
                .buttonStyle(.link)

            HStack(alignment: .center, spacing: 14) {
                Text(checklist.emoji).font(.system(size: 52))
                VStack(alignment: .leading, spacing: 4) {
                    Text(checklist.title).font(.largeTitle.bold())
                    Text(checklist.subtitle).foregroundStyle(.secondary)
                }
            }
            HStack {
                ProgressView(value: Double(done), total: Double(max(items.count, 1))).tint(.green)
                    .frame(maxWidth: 300)
                Text("\(done) of \(items.count) seen").font(.headline.monospacedDigit())
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 16) {
                ForEach(items) { item in
                    entry(item, isSeen: item.isSeen(seen))
                }
            }
        }
    }

    private func entry(_ item: ChecklistItem, isSeen: Bool) -> some View {
        // Open the species you've seen, else the first option.
        let target = item.species.first { seen.contains($0.id) } ?? item.species.first
        return Button {
            if let target { nav.cameFromExplore = false; nav.show(species: target.id) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    PhotoFrame(url: target?.photoURL(.small), width: 150, height: 112, cornerRadius: 8)
                        .opacity(isSeen ? 1 : 0.55)
                    if isSeen {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white, .green)
                            .padding(5)
                    }
                }
                HStack(spacing: 4) {
                    Text(item.name).font(.callout.weight(isSeen ? .semibold : .regular)).lineLimit(1)
                    if let status = target?.status, status >= .nearThreatened { StatusBadge(status: status) }
                }
                if let detail = item.detail {
                    Text(detail).font(.caption).italic(item.species.count == 1)
                        .foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .frame(width: 150, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(target == nil)
    }
}
