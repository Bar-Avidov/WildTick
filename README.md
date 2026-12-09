# WildTick

A native macOS app for wildlife photographers and naturalists: a **tick list of
every species on Earth**: mammals, birds, reptiles and amphibians so far, plus a **world map** of where
you saw each one.

- Browse ~6,700 mammals, ~11,000 birds, ~12,600 reptiles and ~9,000 amphibians with photos, common and scientific names
- Tick off a species by logging a sighting: date, place on the map, notes
- See every sighting as a pin on a world map (standard, satellite or hybrid)
- Track your progress: species seen, by order, by country

## Build and run

Requires macOS 14+ and Swift (the free Xcode Command Line Tools are enough).

```bash
./scripts/build-app.sh   # builds and installs into /Applications
open /Applications/WildTick.app
```

Use `./scripts/build-app.sh --no-install` to only build `build/WildTick.app`.

## Data

- **Species data** comes from the [iNaturalist API](https://api.inaturalist.org/v1/docs/).
  It is downloaded once and cached locally. Photos are shown with their
  photographer's credit and license.
- **Your sightings** are stored only on your Mac, as JSON in
  `~/Library/Application Support/WildTick/`. Nothing is uploaded anywhere.
- **Maps** use Apple MapKit (built into macOS, no API key).

## Credits

Species information and photos courtesy of [iNaturalist](https://www.inaturalist.org)
and its community of observers. Each photo's license is shown with it.

## License

MIT, see [LICENSE](LICENSE).
