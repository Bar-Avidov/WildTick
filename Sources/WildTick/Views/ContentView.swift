import SwiftUI

/// The three main screens, switched from the toolbar.
enum Screen: String, CaseIterable, Identifiable {
    case species = "Species"
    case map = "Map"
    case explore = "Explore"
    case lists = "Checklists"
    case tree = "Tree"
    case progress = "Progress"
    case journal = "Journal"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .species: "list.bullet.rectangle"
        case .map: "map"
        case .explore: "binoculars"
        case .lists: "checklist"
        case .tree: "arrow.triangle.branch"
        case .progress: "chart.bar"
        case .journal: "book"
        }
    }
    /// ⌘1 … ⌘7
    var shortcut: KeyEquivalent {
        switch self {
        case .species: "1"
        case .map: "2"
        case .explore: "3"
        case .lists: "4"
        case .tree: "5"
        case .progress: "6"
        case .journal: "7"
        }
    }
}

/// The main window. A "Species | Map | Progress" switch sits in the middle of the
/// toolbar so every screen is always one click away (it used to be a sidebar,
/// which macOS could hide — and then the Map was unreachable).
struct ContentView: View {
    @Environment(SpeciesStore.self) private var speciesStore
    @Environment(SightingStore.self) private var sightingStore
    @Environment(AppNavigation.self) private var nav
    @State private var showingLogSheet = false

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .navigation) { seenCounter }
                    ToolbarItem(placement: .principal) { screenSwitcher }
                    ToolbarItem(placement: .primaryAction) {
                        // Log a day out: one place + date, tick every species seen.
                        Button { showingLogSheet = true } label: {
                            Label("Log Sightings", systemImage: "plus")
                        }
                        .keyboardShortcut("n", modifiers: [.command, .shift])
                        .help("Log sightings — one place and date, many species (⇧⌘N)")
                        .disabled(speciesStore.species.isEmpty)
                    }
                }
                .sheet(isPresented: $showingLogSheet) {
                    // From Explore: start at the park being explored.
                    LogSightingSheet(park: nav.screen == .explore ? nav.exploreTarget : nil)
                }
        }
        .background(shortcutButtons)
    }

    @ViewBuilder private var content: some View {
        switch speciesStore.state {
        case .loaded:
            switch nav.screen {
            case .species: BrowseView()
            case .map: MapScreen()
            case .explore: ExploreScreen()
            case .lists: ChecklistsScreen()
            case .tree: TreeScreen()
            case .progress: ProgressScreen()
            case .journal: JournalScreen()
            }
        case .loading(let done, let total):
            DownloadingView(group: speciesStore.group, done: done, total: total)
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't reach iNaturalist", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Try again") { Task { await speciesStore.download() } }
            }
        case .idle:
            ProgressView()
        }
    }

    private var screenSwitcher: some View {
        @Bindable var nav = nav
        return Picker("Screen", selection: $nav.screen) {
            ForEach(Screen.allCases) { s in
                Label(s.rawValue, systemImage: s.symbol).tag(s)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 640)
        .disabled(speciesStore.state != .loaded)
    }

    /// Left of the toolbar: 🐾 | 🐦 | 🦎 | 💧 group switch (⌥⌘1–4), then "42 / 6,880" seen in that group.
    /// Every screen shows the chosen group; the Journal and Map always show all your sightings.
    private var seenCounter: some View {
        HStack(spacing: 8) {
            Picker("Group", selection: Binding(get: { speciesStore.group }, set: { speciesStore.select($0) })) {
                ForEach(SpeciesGroup.all) { g in
                    Image(systemName: g.symbol).help(g.name).tag(g)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 150)
            .help("Mammals, birds, reptiles or amphibians (⌥⌘1–4)")

            Text(speciesStore.state == .loaded
                 ? "\(speciesStore.inCurrentGroup(sightingStore.seenSpeciesIDs).count) / \(speciesStore.species.count.formatted())"
                 : "…")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .help("\(speciesStore.group.name) seen")
        }
    }

    /// Invisible buttons that give ⌘1 / ⌘2 / ⌘3 keyboard shortcuts.
    private var shortcutButtons: some View {
        ZStack {
            ForEach(Screen.allCases) { s in
                Button(s.rawValue) { nav.screen = s }
                    .keyboardShortcut(s.shortcut, modifiers: .command)
            }
            ForEach(Array(SpeciesGroup.all.enumerated()), id: \.offset) { i, g in
                Button(g.name) { speciesStore.select(g) }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.command, .option])
            }
        }
        .opacity(0)
        .allowsHitTesting(false)
        .disabled(speciesStore.state != .loaded)
    }
}

/// Shown only on first launch while the species list downloads.
struct DownloadingView: View {
    let group: SpeciesGroup
    let done: Int
    let total: Int

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: group.symbol + ".fill")
                .font(.system(size: 48))
                .foregroundStyle(.tint)
            Text("Downloading the \(group.name.lowercased()) list from iNaturalist…")
                .font(.title3)
            ProgressView(value: Double(done), total: Double(max(total, 1)))
                .frame(width: 320)
            Text(total > 0 ? "\(done.formatted()) of \(total.formatted()) species" : "Starting…")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("This only happens once — after that it's saved on your Mac.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(40)
    }
}
