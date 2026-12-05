import SwiftUI
import MapKit

/// The "Where it lives" section of a species page:
/// mini map with iNaturalist's observation grid + your sightings, and continent chips.
struct RangeSection: View {
    let species: Species
    let sightings: [Sighting]
    @Environment(RangeStore.self) private var rangeStore
    /// Show iNaturalist's "known range" (pink) under the sightings — remembered for every species.
    @AppStorage("showKnownRange") private var showKnownRange = true

    var body: some View {
        let range = rangeStore.ranges[species.id]
        let hasKnown = rangeStore.hasKnownRange[species.id] == true

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Where it lives").font(.headline)
                Spacer()
                if hasKnown {
                    Toggle(isOn: $showKnownRange) {
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2).fill(Color.pink.opacity(0.35))
                                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.pink, lineWidth: 1))
                                .frame(width: 14, height: 10)
                            Text("Known range")
                        }
                    }
                    .toggleStyle(.checkbox)
                    .help("Pink: where experts say the species lives (from iNaturalist, mostly IUCN maps). Orange squares: where people actually photographed it.")
                }
            }
            .frame(maxWidth: 560)

            // The map only appears once we know where to zoom, so it loads tiles once —
            // straight at the right place — instead of loading the world first and then zooming.
            Group {
                if let range {
                    RangeMapView(taxonID: species.id, region: range.fitRegion, sightings: sightings,
                                 showKnownRange: hasKnown && showKnownRange)
                } else if rangeStore.failed.contains(species.id) {
                    RangeMapView(taxonID: species.id, region: nil, sightings: sightings,
                                 showKnownRange: hasKnown && showKnownRange)
                } else {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.quaternary)
                        .overlay(ProgressView().controlSize(.small))
                }
            }
            .frame(maxWidth: 560, minHeight: 340, maxHeight: 340)   // taller and narrower than the panel
            .clipShape(RoundedRectangle(cornerRadius: 10))

            if let range {
                if range.total == 0 {
                    Text("No wild observations on iNaturalist yet.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    continentChips(range)
                    Text("Orange squares: \(range.total.formatted()) verified wild observations on iNaturalist (zoo animals excluded, introduced populations included).\(hasKnown && showKnownRange ? " Pink: the known range." : "")\(sightings.isEmpty ? "" : " Red pins are your sightings.")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if rangeStore.failed.contains(species.id) {
                HStack {
                    Text("Couldn't load the range.").font(.callout).foregroundStyle(.secondary)
                    Button("Try again") { Task { await rangeStore.load(species.id) } }
                }
            }
        }
        .task {
            async let known: Void = rangeStore.checkKnownRange(species.id)
            await rangeStore.load(species.id)
            await known
        }
    }

    private func continentChips(_ range: SpeciesRange) -> some View {
        HStack(spacing: 6) {
            ForEach(range.continentShares.prefix(4), id: \.continent) { item in
                HStack(spacing: 4) {
                    Text(item.continent.rawValue).fontWeight(.semibold)
                    Text(item.share.formatted(.percent.precision(.fractionLength(0))))
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Color.orange.opacity(item.share >= 0.5 ? 0.25 : 0.12), in: Capsule())
            }
        }
    }
}

/// An Apple map (MKMapView) with iNaturalist's observation grid drawn on top.
/// SwiftUI's own Map can't show tile overlays yet, so this wraps the AppKit map view.
struct RangeMapView: NSViewRepresentable {
    let taxonID: Int
    let region: MKCoordinateRegion?
    let sightings: [Sighting]
    var showKnownRange = false

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MKMapView {
        // Created at roughly its final size, and placed on the range straight away,
        // so the first tiles requested are the right ones.
        let map = MKMapView(frame: NSRect(x: 0, y: 0, width: 560, height: 340))
        map.delegate = context.coordinator
        map.preferredConfiguration = MKStandardMapConfiguration(emphasisStyle: .muted)
        map.showsZoomControls = true
        map.showsCompass = false
        map.setRegion(region ?? SpeciesRange.world(), animated: false)
        map.addOverlay(INatTileOverlay(template: RangeStore.gridTileTemplate(taxonID), cacheKey: "grid-\(taxonID)"), level: .aboveRoads)
        return map
    }

    func updateNSView(_ map: MKMapView, context: Context) {
        // Known range: pink layer underneath the orange observation squares.
        let c = context.coordinator
        if showKnownRange, c.knownRange == nil {
            let overlay = INatTileOverlay(template: RangeStore.knownRangeTileTemplate(taxonID), cacheKey: "range-\(taxonID)")
            c.knownRange = overlay   // set first: the renderer checks it
            map.insertOverlay(overlay, at: 0, level: .aboveRoads)
        } else if !showKnownRange, let overlay = c.knownRange {
            map.removeOverlay(overlay)
            c.knownRange = nil
        }

        // Your sightings as red pins.
        let ids = sightings.map(\.id)
        if ids != context.coordinator.pinnedIDs {
            context.coordinator.pinnedIDs = ids
            map.removeAnnotations(map.annotations)
            map.addAnnotations(sightings.map { s in
                let pin = MKPointAnnotation()
                pin.coordinate = s.coordinate
                pin.title = s.displayPlace
                return pin
            })
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var pinnedIDs: [UUID] = []
        var knownRange: INatTileOverlay?

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tiles = overlay as? MKTileOverlay {
                let renderer = MKTileOverlayRenderer(tileOverlay: tiles)
                renderer.alpha = tiles === knownRange ? 0.6 : 0.85
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            let view = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: "sighting")
            view.markerTintColor = .systemRed
            view.glyphImage = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: nil)
            return view
        }
    }
}

/// Map tiles from iNaturalist (observation grid or points), used by the range map and Explore.
/// - Fetched with our User-Agent (iNaturalist asks apps to identify themselves).
/// - Treated as 512-px tiles (that's what iNaturalist sends), so MapKit asks for ~4× fewer.
/// - Saved on disk for 30 days, so reopening a species shows its map instantly, even offline.
final class INatTileOverlay: MKTileOverlay {
    /// Names the saved files, e.g. "grid-42048" → grid-42048_3_4_2.png
    let cacheKey: String

    /// ~/Library/Caches/WildTick/tiles — macOS may clear it if space runs low; tiles just re-download.
    private static let cacheFolder: URL = {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WildTick/tiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    private static let maxAge: TimeInterval = 30 * 24 * 3600

    init(template: String, cacheKey: String) {
        // Keep only filename-safe characters ("place_id=69020" → "place_id_69020").
        self.cacheKey = String(cacheKey.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" })
        super.init(urlTemplate: template)
        canReplaceMapContent = false
        tileSize = CGSize(width: 512, height: 512)
        maximumZ = 12
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let file = Self.cacheFolder.appendingPathComponent("\(cacheKey)_\(path.z)_\(path.x)_\(path.y).png")

        // 1. Saved copy that's less than 30 days old? Use it — no network at all.
        if let modified = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(modified) < Self.maxAge,
           let data = try? Data(contentsOf: file) {
            result(data, nil)
            return
        }

        // 2. Otherwise download it and save it for next time.
        var request = URLRequest(url: url(forTilePath: path))
        request.setValue(INaturalistClient.userAgent, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let data, (response as? HTTPURLResponse)?.statusCode == 200 {
                try? data.write(to: file, options: .atomic)
            }
            result(data, error)
        }.resume()
    }
}
