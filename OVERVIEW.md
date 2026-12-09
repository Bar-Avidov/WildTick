# WildTick — Project Overview

A living document: the big idea, how the app is put together, what's done,
and what's next. Updated after every round of work.

## The idea

A personal **tick list of every species on Earth** for a wildlife photographer.
Start with mammals, then birds, reptiles, and so on. Every sighting is stored
with *where* and *when*, so the life list doubles as a **world map of your travels**.

## How it fits together

```
   iNaturalist API  ──(download once)──▶  SpeciesStore ──▶ species-40151.json (cache)
   (species, photos)                          │
                                              ▼
                                    ┌─────────────────────┐
        Apple Maps ◀──────────────▶ │   Screens (SwiftUI)  │
   (map, place search, country)     │ Species · Map · Prog │
                                    └─────────────────────┘
                                              ▲
                                              │
                                        SightingStore ──▶ sightings.json (YOUR data)
```

- **Species** = reference data from iNaturalist. Read-only, cached on disk.
- **Sighting** = your record: species + date + coordinates + place + country + notes.
- "Seen" = a species with at least one sighting. Nothing else to keep in sync.
- All data lives in `~/Library/Application Support/WildTick/` as readable JSON.

## Code map

| Folder / file | What it does |
|---|---|
| `App/WildTickApp.swift` | Start of the app; creates the stores, opens the window |
| `App/AppNavigation.swift` | Which screen is showing + the order filter (shared so Tree can open Species) |
| `Models/Species.swift` | What a species is; photo sizes; `SpeciesGroup` (Mammals, Birds, Reptiles, Amphibians); each species knows its group |
| `Models/HigherTaxon.swift` | Orders, families and bigger branches: English names + tree shape |
| `Models/ConservationStatus.swift` | IUCN categories (NT, VU, EN, CR…), colours, the small status badge |
| `Models/Checklist.swift` | Themed checklists (Big Five, Bears, Deer…): by family, or hand-picked "any of" slots |
| `Models/Sighting.swift` | A sighting: exact pin + spot label + park/area; `Visit` = one day in one area; `Stay` = consecutive days in one area |
| `Services/INaturalistClient.swift` | Talks to iNaturalist (1 request/sec, identifies itself) |
| `Services/SpeciesStore.swift` | Species + taxonomy for every group (each downloaded the first time it's opened, ~2.5 min for birds/reptiles), the current group, English names, search (current or all groups), the tree |
| `Services/SightingStore.swift` | Your sightings: add, delete, save |
| `Services/RangeStore.swift` | Where a species lives: iNaturalist observation grid → continents (%) and map zoom, saved to ranges.json; whether a "known range" map exists (known-ranges.json) |
| `Services/SimilarStore.swift` | Look-alike species ("often confused with"), saved to similar.json |
| `Services/RarityStore.swift` | Wild sightings per species, per group (10–25 requests each, refreshed every 60 days), saved to rarity-<group>.json |
| `Services/WikiStore.swift` | Wikipedia opening paragraph per species (comes with iNaturalist's species data), saved to wikipedia.json |
| `Services/ExploreStore.swift` | Explore: place search (iNaturalist + Apple Maps), species recorded in a place/radius, individual observations |
| `Services/Places.swift` | Apple Maps: place search; `describeSpot` = pin → park (nature areas only), spot label ("950 m from Grey Refuge Trailhead"), country |
| `Services/Storage.swift` | Reading/writing the JSON files |
| `Views/ContentView.swift` | Window layout: group switch 🐾/🐦/🦎/💧 (⌥⌘1–4) + seen count, screen switch (⌘1–7: Species · Map · Explore · Checklists · Tree · Progress · Journal), "+" Log Sightings (⇧⌘N) + current screen; first-run download screen |
| `Views/TreeScreen.swift` | Cladogram of the orders; green = branches you've seen; click to browse |
| `Views/ExploreScreen.swift` | "What could I see here?": park search, species most-observed first, park overview map; click a species → `ParkSightingsSection` (its sightings there) + "Open species page" button |
| `Views/ChecklistsScreen.swift` | Checklist cards with progress, one section per group (current group first); open one to tick through it |
| `Models/Rarity.swift` | Rarity 1–5 (Common → Very rare): formula + the ◆◆◆◇◇ badge |
| Log a whole visit at once (toolbar "+" ⇧⌘N, Explore "I was here", species page, map pin) | A safari day = 20 species at one place and date; ticking from what's recorded there beats typing 20 names. Saved as separate sightings, so everything else (lists, map, progress) just works |
| Visits aren't stored — they're worked out from sightings (same day + same place name) | Nothing can get out of step; editing a visit just updates its sightings together (one save) |
| Log the exact pin; the park is found from it (Apple Maps "area of interest", nature names only — not malls or business parks), else an area you used within 5 km, else the town. Editable | You click the field or hill you remember; the app groups it under "Torres del Paine" for you |
| Journal groups consecutive days (≤2 days apart) in the same area into a stay | A 4-day park visit inside a 3-month trip reads as one entry, with every spot on one map |
| One current group (Mammals / Birds / Reptiles / Amphibians) for Species, Explore, Tree and Progress; the form's "recorded here" list starts on it but has its own group switch; Journal, Map and the species search in the form cover all groups | A day out has both a leopard and a hornbill; the lists stay focused. Checklists cover all four groups (each list has a `group`) |
| Editing a day keeps each sighting's own pin unless you click the map | Several spots in a day are no longer flattened into one |
| `Views/AboutSection.swift` | "About": Wikipedia summary (via iNaturalist), the article's infobox range map picture (Wikipedia API, cached in wikipedia-ranges.json, click to enlarge, credited) and an orange note when the article is about a different scientific name, naming the species iNaturalist files that name under now ("Open it") |
| `Views/LookAlikesSection.swift` | "Often confused with" cards on the species page |
| `Views/BrowseView.swift` | Species list with search, seen/not-seen and order filters |
| `Views/SpeciesDetailView.swift` | One species: names/info left, photo top right; About (Wikipedia); range map; look-alikes; your sightings |
| `Views/RangeMapView.swift` | "Where it lives": mini map with iNaturalist grid overlay (cached on disk) + your pins, continent chips |
| `Views/HoverPreview.swift` | `.photoPreview(...)`: rest the mouse on a small photo → big 500-px version pops up (form, lists, Explore, look-alikes, Journal, Progress) |
| `Views/SearchBox.swift` | The one search box used everywhere: 🔍 + text + ✕, click anywhere in it to type |
| `Views/FitAboveDock.swift` | `.fitAboveDock(...)`: pop-up sheets size themselves to end above the Dock — use it for every sheet |
| `Views/JournalScreen.swift` | Journal (⌘7): stays (consecutive days in one park) → days, by year, searchable; a stay = all its spots on one map + all species; a day = its spots, notes, species; edit / add species / delete |
| `Views/LogSightingSheet.swift` | The sighting form: one date + place, many species — "Add a species by name" box (Return adds the top result), "Your list", then "Recorded here" (iNaturalist) to tick; ⌘Return saves one sighting per species. Map shows your earlier spots as blue dots (click = exact same pin, park, label); a pin within 1 km of one offers "Use that spot". |
| `Views/MapScreen.swift` | World map of photo pins, Drop Pin mode, place search, satellite |
| `Views/ProgressScreen.swift` | Scoreboard: total, year lists (species + new per year), countries map, badges, by order, countries, recent |
| `Models/Badges.swift` | Badges worked out from sightings every time (all groups): species milestones, first of each group, countries/continents, Big Day, Big Year, rare/threatened, completed checklists — with date earned or progress |
| `Services/CountryShapes.swift` + `Views/CountriesMapView.swift` | Countries map: Natural Earth 110m borders (public domain, ~840 KB, downloaded once to countries-110m.geojson), shaded by species count, click for count |
| Sighting rows (species page) and Journal cards | Species page: each sighting opens its day in the Journal (expanding its stay/trip); ⋯ menu: Open in Journal, Change Species, Delete (confirmed). Journal cards: ⋯ button with Open Species Page, Change Species, Delete (confirmed) |
| `Views/ChangeSpeciesSheet.swift` | Fix a wrong ID: swap one sighting's species, keeping date, pin, park, notes. Shows iNaturalist records within 50 km for the current species (warns at 0) and its same-family relatives recorded there. Opened from "Wrong species?" on the species page or the Journal card menu. Merges if that species is already in the visit |
| `Services/TripStore.swift` + `Views/TripSheet.swift` | Trips: name + first/last day + notes in trips.json. Sightings aren't assigned — every stay starting inside the dates belongs to the trip |
| `scripts/build-app.sh` | Builds `build/WildTick.app` (with the icon) and installs it in /Applications (`--no-install` to skip) |
| `scripts/make-icon.swift` | Draws the app icon in code (sunset safari, paw, green tick) |
| `scripts/build-icon.sh` | Re-draws the icon → `Resources/AppIcon.icns` (only after editing the icon) |

## Decisions log

| Decision | Why |
|---|---|
| Native Mac app in Swift + SwiftUI | Best Mac feel; most code reusable for an iPhone app later |
| iNaturalist for species data | Free, no key, photos with licenses, global coverage |
| Apple Maps, not Google Maps | Built in, free, no key; Google has no native Mac SDK |
| JSON files instead of SwiftData | SwiftData needs full Xcode; JSON is simpler and portable |
| Species sorted by iNaturalist observation count | Familiar animals first, obscure shrews last |
| "Drop Pin" mode on the map | Stops accidental sightings while panning around |
| MIT license, no secrets in code | Ready to publish on GitHub any time |
| Photos never cropped on species page / list; pins crop from the top | Centre crops cut heads off; whole photo respects the photographer's framing |
| Small photo sizes (240 px list, 500 px page) | Light and fast; no need for large images |
| Toolbar switch (Species · Map · Tree · Progress, ⌘1–4) instead of a sidebar | The sidebar could be hidden, leaving the Map unreachable |
| English + Latin for orders and families ("Bats · Chiroptera") | Readable for everyday use, precise for science |
| Taxonomy saved separately (`taxonomy-40151.json`, 3 requests) | Adding it didn't need the 40-second species re-download |
| Species list sort menu (most observed · name · scientific · taxonomic · recently seen), remembered | The default order was invisible; now it's always labelled. Ties fall back to "most observed" |
| Range = iNaturalist observations (verified, non-captive), not expert range maps | Free, global, every species; zoo animals excluded; introduced populations included (useful for ID) |
| Plus an optional pink "Known range" layer (iNaturalist's expert range maps, mostly IUCN), when one exists | Fills gaps where few people photograph (e.g. wolves in Asia); light tiles (a few KB). iNaturalist's AI "expected range" was skipped: ~500 KB per tile |
| Map zoom: cells with ≥0.2% of sightings (min 3); spread over >220° of longitude → whole world | The old 1% rule cut off big but less-photographed parts of a range (Grey Wolf in Asia) |
| Rarity 1–5 = wild iNaturalist sightings in 10× steps (5,000+ · 500+ · 50+ · 5+ · under 5), one level rarer if Endangered/Critically Endangered | Public, covers every species, zoo photos excluded (Giant Panda: 1,595 photos, 32 wild). Measures how often people *see* it — under-photographed regions look rarer |
| Continents from simple lat/lng boxes on an ~11° grid | One request per species; precise enough for "African or South American?" |
| Mini map uses AppKit MKMapView, not SwiftUI Map | SwiftUI's Map can't draw tile overlays yet |
| Range map opens already zoomed; 512-px tiles; tiles cached 30 days in ~/Library/Caches/WildTick/tiles | Each iNaturalist tile takes ~1 s to generate: avoid loading twice, request 4× fewer, never re-download |
| Icon drawn in code, not a design tool | Sharp at every size, easy to tweak, reproducible from the repo |
| Tree follows iNaturalist's classification, not a custom phylogeny | One consistent source; where iNat doesn't resolve branching, orders fan out from one point |
| Extinct species and humans hidden (6,880 → 6,694 living wild mammals) | Fossils like cave bear can't be ticked; *Homo sapiens* topped "most observed" |
| Species cache versioned (`species-v2-…`) | Adding fields (status, extinct) re-downloads once, automatically |
| Explore = iNaturalist observations in a place, sorted by count | Best free proxy for "how likely am I to see it here" |
| Blurred (obscured) locations shown as grey "approximate" pins | iNaturalist hides exact spots of threatened species from poachers; we respect that |
| Checklists defined in code from families or hand-picked slots | Stay correct automatically as the species list updates |
| Explore: clicking a species shows its sightings in the park (right side); an "Open species page" button goes to its page, which has "‹ Back to <park>" (⌘[) | A click to look shouldn't leave the park; Explore remembers park, species, filter and position |
| Explore search also asks Apple Maps; those results explore a 10 km circle around the spot | iNaturalist only has parks someone drew an outline for — most Israeli parks (Ramon Crater, Carmel, Ein Gedi) are missing |

## Roadmap

### v1 — the core ✅ (built)
- [x] Download + cache all 6,880 mammal species
- [x] Browse, search, filter (seen / not seen / by order)
- [x] Species page with photo credit and links
- [x] Log a sighting: date, place search or click on map, notes
- [x] World map with photo pins, satellite view, Drop Pin
- [x] Progress screen: total, by order, countries, recent
- [x] English names for orders and families
- [x] Tree screen: cladogram of orders, green where you've seen species
- [x] Sort the species list (5 ways; taxonomic view grouped under order headers)
- [x] "Where it lives" on each species: mini range map + continent percentages
- [x] Better range map: smarter zoom + "Known range" layer
- [x] Wikipedia summary ("About") on each species page
- [x] Rarity 1–5 on species pages, lists and Explore; "Rarest first" sort
- [x] Log many species at once (same place and date), ticking from species recorded there
- [x] Journal: all visits (date + place), edit date/place/notes/species, add species, delete
- [x] Exact spots with automatic park detection; Journal groups days in the same park
- [x] Trips (named date ranges) above parks in the Journal, with trip map, species and "new for you"
- [x] Checklists for birds, reptiles and amphibians (26 new)
- [x] Year lists, badges, countries map
- [x] Conservation status badges + "Threatened" filter
- [x] Look-alike species on each species page
- [x] Themed checklists (13 lists)
- [x] Explore: search a park or click the map → species there, new-for-me, observation map + list
- [x] Explore: also search Apple Maps, for parks iNaturalist has no boundary for (e.g. Ramon Crater, Carmel)

### v2 — photographer features
- [ ] Attach your own photo to a sighting
- [ ] Read GPS + date from a dropped photo (EXIF) to place the pin automatically
- [ ] Shade countries on the map by species count
- [ ] Edit an existing sighting; filter the map by year / trip
- [ ] Pin clustering when many sightings overlap

### v3 — discovery and more groups
- [x] Birds and reptiles (group switch in the toolbar)
- [x] Amphibians
- [ ] Fish, butterflies…; bird/reptile/amphibian checklists
- [x] App icon
- [ ] About screen with iNaturalist credit
- [ ] Publish on GitHub with a downloadable release
