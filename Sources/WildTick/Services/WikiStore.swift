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

    // MARK: - Range map from the article's infobox

    /// The range map picture in a Wikipedia article's infobox (`range_map = …`).
    struct RangeMap: Codable {
        var imageURL: String? = nil   // nil = article has none
        var caption = ""
        var credit = ""               // "Artist · CC BY-SA 3.0"
        var pageURL: String? = nil    // the file's page, for the licence
    }

    private(set) var rangeMaps: [Int: RangeMap] = [:]
    private var rangeInFlight: Set<Int> = []
    private let rangeFile = "wikipedia-ranges.json"

    /// Two small Wikipedia requests per species, ever: the infobox, then the picture's URL and credit.
    func loadRangeMap(_ taxonID: Int, article: URL?) async {
        if rangeMaps.isEmpty { rangeMaps = Storage.load([Int: RangeMap].self, from: rangeFile) ?? [:] }
        guard rangeMaps[taxonID] == nil, !rangeInFlight.contains(taxonID), let article,
              let host = article.host, host.hasSuffix("wikipedia.org") else { return }
        rangeInFlight.insert(taxonID)
        defer { rangeInFlight.remove(taxonID) }
        let title = article.lastPathComponent.removingPercentEncoding ?? article.lastPathComponent
        let api = "https://\(host)/w/api.php"

        struct Pages: Decodable {
            struct Query: Decodable {
                struct Page: Decodable {
                    struct Revision: Decodable {
                        struct Slots: Decodable { struct Main: Decodable { let content: String }; let main: Main }
                        let slots: Slots
                    }
                    struct Info: Decodable {
                        struct Meta: Decodable { let value: String? }
                        let thumburl: String?
                        let descriptionurl: String?
                        let extmetadata: [String: Meta]?
                    }
                    let revisions: [Revision]?
                    let imageinfo: [Info]?
                }
                let pages: [Page]
            }
            let query: Query?
        }
        func get(_ items: [URLQueryItem]) async throws -> Pages {
            var c = URLComponents(string: api)!
            c.queryItems = items + [.init(name: "format", value: "json"), .init(name: "formatversion", value: "2")]
            var request = URLRequest(url: c.url!)
            request.setValue(INaturalistClient.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return try JSONDecoder().decode(Pages.self, from: data)
        }
        do {
            let page = try await get([.init(name: "action", value: "query"), .init(name: "prop", value: "revisions"),
                                      .init(name: "rvprop", value: "content"), .init(name: "rvslots", value: "main"),
                                      .init(name: "redirects", value: "1"), .init(name: "titles", value: title)])
            let wikitext = page.query?.pages.first?.revisions?.first?.slots.main.content ?? ""
            guard let file = Self.field("range_map", in: wikitext) else {
                rangeMaps[taxonID] = RangeMap()
                Storage.save(rangeMaps, to: rangeFile)
                return
            }
            var map = RangeMap(caption: Self.plainWikitext(Self.field("range_map_caption", in: wikitext) ?? ""))
            let info = try await get([.init(name: "action", value: "query"), .init(name: "titles", value: "File:" + file),
                                      .init(name: "prop", value: "imageinfo"), .init(name: "iiprop", value: "url|extmetadata"),
                                      .init(name: "iiurlwidth", value: "900")])
            if let i = info.query?.pages.first?.imageinfo?.first {
                map.imageURL = i.thumburl
                map.pageURL = i.descriptionurl
                let artist = Self.plainText(i.extmetadata?["Artist"]?.value ?? "").replacingOccurrences(of: "*", with: "")
                let licence = i.extmetadata?["LicenseShortName"]?.value ?? ""
                map.credit = [artist, licence].filter { !$0.isEmpty }.joined(separator: " · ")
            }
            rangeMaps[taxonID] = map
            Storage.save(rangeMaps, to: rangeFile)
        } catch {
            // Offline: try again next time.
        }
    }

    /// `| range_map = Leopard distribution.jpg` → "Leopard distribution.jpg"
    private static func field(_ name: String, in wikitext: String) -> String? {
        let pattern = "\\|\\s*\(name)\\s*=[^\\n|]*"
        guard let r = wikitext.range(of: pattern, options: .regularExpression) else { return nil }
        let line = String(wikitext[r])
        guard let eq = line.firstIndex(of: "=") else { return nil }
        let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    /// "Distribution of the [[leopard|leopards]]<ref name=IUCN/>" → "Distribution of the leopards"
    private static func plainWikitext(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<ref[^>]*/>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "<ref[^>]*>.*?</ref>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\[\\[[^\\]|]*\\|([^\\]]*)\\]\\]", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "[[", with: "").replacingOccurrences(of: "]]", with: "")
        t = t.replacingOccurrences(of: "'''", with: "").replacingOccurrences(of: "''", with: "")
        return plainText(t)
    }

    // MARK: - Is the article about this name?

    /// The scientific name the summary is about: the first italic two- or three-word name,
    /// e.g. "The **gray brocket** (***Mazama gouazoubira***)…" → "Mazama gouazoubira".
    static func articleName(in summary: String) -> String? {
        guard let r = summary.range(of: "\\*+[A-Z][a-z]+ [a-z]+( [a-z]+)?\\*+", options: .regularExpression) else { return nil }
        return summary[r].trimmingCharacters(in: CharacterSet(charactersIn: "*"))
    }

    /// What iNaturalist files an (older) name under today.
    struct CurrentName { let id: Int; let name: String; let common: String? }
    private(set) var currentNames: [String: CurrentName] = [:]

    func resolve(_ name: String) async {
        guard currentNames[name] == nil else { return }
        struct Response: Decodable {
            struct Taxon: Decodable { let id: Int; let name: String; let rank: String; let preferredCommonName: String?; let matchedTerm: String? }
            let results: [Taxon]
        }
        var c = URLComponents(string: "https://api.inaturalist.org/v1/taxa")!
        c.queryItems = [.init(name: "q", value: name), .init(name: "per_page", value: "5"), .init(name: "locale", value: "en")]
        var request = URLRequest(url: c.url!)
        request.setValue(INaturalistClient.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let r = try? decoder.decode(Response.self, from: data),
              let t = r.results.first(where: { $0.rank == "species" && ($0.matchedTerm ?? $0.name).caseInsensitiveCompare(name) == .orderedSame })
        else { return }
        currentNames[name] = CurrentName(id: t.id, name: t.name, common: t.preferredCommonName)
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
