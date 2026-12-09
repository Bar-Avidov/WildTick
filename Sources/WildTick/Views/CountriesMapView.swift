import SwiftUI
import MapKit

/// World map with each country you've logged wildlife in, coloured by how many species
/// (light green = 1, dark green = 40+). Click a country for its name and count.
struct CountriesMap: View {
    /// Country name (from your sightings) → number of species.
    let counts: [String: Int]
    @Environment(CountryShapes.self) private var shapes
    @State private var picked: (name: String, count: Int)?

    static let bins: [(range: ClosedRange<Int>, label: String, opacity: Double)] = [
        (1...1, "1", 0.25), (2...5, "2–5", 0.4), (6...15, "6–15", 0.55), (16...40, "16–40", 0.72), (41...Int.max, "41+", 0.9),
    ]
    static func opacity(_ count: Int) -> Double { bins.first { $0.range.contains(count) }?.opacity ?? 0.25 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                if shapes.isLoaded {
                    CountriesMapView(countries: matched, onPick: { picked = $0 })
                } else if shapes.failed {
                    RoundedRectangle(cornerRadius: 10).fill(.quaternary)
                        .overlay(VStack {
                            Text("Couldn't download the country borders.").foregroundStyle(.secondary)
                            Button("Try again") { Task { await shapes.load() } }
                        })
                } else {
                    RoundedRectangle(cornerRadius: 10).fill(.quaternary).overlay(ProgressView().controlSize(.small))
                }
                if let picked {
                    Text("\(picked.name) · \(picked.count) species")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                        .padding(10)
                }
            }
            .frame(minHeight: 320, maxHeight: 320)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            HStack(spacing: 10) {
                ForEach(Self.bins, id: \.label) { bin in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.green.opacity(bin.opacity)).frame(width: 14, height: 10)
                        Text(bin.label).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("species").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !unmatched.isEmpty {
                    Text("Not on the map: \(unmatched.joined(separator: ", "))").font(.caption).foregroundStyle(.tertiary)
                }
            }
            Text("Borders: Natural Earth (public domain). Click a country for its count.")
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .task { await shapes.load() }
    }

    private var matched: [(name: String, count: Int, polygons: [MKPolygon])] {
        counts.compactMap { name, count in
            shapes.country(named: name).map { (name, count, $0.polygons) }
        }
    }

    private var unmatched: [String] {
        guard shapes.isLoaded else { return [] }
        return counts.keys.filter { $0 != "Unknown" && shapes.country(named: $0) == nil }.sorted()
    }
}

/// The AppKit map underneath (SwiftUI's Map can't draw country polygons with click-to-identify).
struct CountriesMapView: NSViewRepresentable {
    let countries: [(name: String, count: Int, polygons: [MKPolygon])]
    let onPick: ((name: String, count: Int)) -> Void

    final class CountryOverlay: MKMultiPolygon {
        var name = ""
        var count = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeNSView(context: Context) -> MKMapView {
        let map = MKMapView(frame: NSRect(x: 0, y: 0, width: 800, height: 320))
        map.delegate = context.coordinator
        map.preferredConfiguration = MKStandardMapConfiguration(emphasisStyle: .muted)
        map.showsZoomControls = true
        map.setRegion(MKCoordinateRegion(center: .init(latitude: 20, longitude: 15),
                                         span: .init(latitudeDelta: 130, longitudeDelta: 360)), animated: false)
        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked(_:)))
        map.addGestureRecognizer(click)
        return map
    }

    func updateNSView(_ map: MKMapView, context: Context) {
        let key = countries.map { "\($0.name)=\($0.count)" }.sorted().joined(separator: ",")
        guard key != context.coordinator.key else { return }
        context.coordinator.key = key
        map.removeOverlays(map.overlays)
        map.addOverlays(countries.map { c in
            let o = CountryOverlay(c.polygons)
            o.name = c.name
            o.count = c.count
            return o
        })
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var key = ""
        let onPick: ((name: String, count: Int)) -> Void
        init(onPick: @escaping ((name: String, count: Int)) -> Void) { self.onPick = onPick }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let o = overlay as? CountryOverlay else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKMultiPolygonRenderer(multiPolygon: o)
            r.fillColor = NSColor.systemGreen.withAlphaComponent(CountriesMap.opacity(o.count))
            r.strokeColor = NSColor.systemGreen.withAlphaComponent(0.9)
            r.lineWidth = 0.8
            return r
        }

        @objc func clicked(_ g: NSClickGestureRecognizer) {
            guard let map = g.view as? MKMapView else { return }
            let point = g.location(in: map)
            let mapPoint = MKMapPoint(map.convert(point, toCoordinateFrom: map))
            for case let o as CountryOverlay in map.overlays {
                guard let r = map.renderer(for: o) as? MKMultiPolygonRenderer else { continue }
                let p = r.point(for: mapPoint)
                if r.path?.contains(p) == true { onPick((o.name, o.count)); return }
            }
        }
    }
}
