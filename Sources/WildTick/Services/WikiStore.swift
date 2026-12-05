import Foundation
import Observation

/// The opening paragraph of a species' Wikipedia article.
/// iNaturalist already includes it with each species, so this is one small request
/// per species, ever — saved to wikipedia.json.
@MainActor @Observable
final class WikiStore {
    private(set) var summaries: [Int: String] = [:]
    private(set) var failed: Set<Int> = []
    private var inFlight: Set<Int> = []
    private let fileName = "wikipedia.json"

    init() {
        summaries = Storage.load([Int: String].self, from: fileName) ?? [:]
    }

    func load(_ taxonID: Int) async {
        guard summaries[taxonID] == nil, !inFlight.contains(taxonID) else { return }
        inFlight.insert(taxonID)
        failed.remove(taxonID)
        defer { inFlight.remove(taxonID) }

        struct Response: Decodable {
            struct Taxon: Decodable { let wikipediaSummary: String? }
            let results: [Taxon]
        }
        do {
            var request = URLRequest(url: URL(string: "https://api.inaturalist.org/v1/taxa/\(taxonID)?locale=en")!)
            request.setValue(INaturalistClient.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let html = try decoder.decode(Response.self, from: data).results.first?.wikipediaSummary ?? ""
            summaries[taxonID] = Self.plainText(html)   // "" = no article; not asked again
            Storage.save(summaries, to: fileName)
        } catch {
            failed.insert(taxonID)
        }
    }

    /// "The <b>gray wolf</b> (<i>Canis lupus</i>) &amp; …" → markdown "The **gray wolf** (*Canis lupus*) & …"
    /// so bold and italics survive, and everything else is plain text.
    static func plainText(_ html: String) -> String {
        var s = html
        for (tag, md) in [("b", "**"), ("strong", "**"), ("i", "*"), ("em", "*")] {
            s = s.replacingOccurrences(of: "<\(tag)>", with: md, options: .caseInsensitive)
                 .replacingOccurrences(of: "</\(tag)>", with: md, options: .caseInsensitive)
        }
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, char) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
                               ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        // Empty markers left by e.g. "<b></b>", and doubled spaces.
        s = s.replacingOccurrences(of: "****", with: "").replacingOccurrences(of: "  ", with: " ")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
