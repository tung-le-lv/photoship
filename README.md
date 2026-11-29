## Photoship

95 built-in photographic styles in 15 families: Clean & Natural, Vibrant & Bold, Bright & Airy,
Soft & Dreamy, Portrait (Korean Glow, Japanese Soft, Hong Kong Film, Parisian Chic, Bollywood Glow
and more), Warm & Golden, Cool & Icy, Dark & Moody, Matte & Faded,
Color Film, Retro Cameras, Cinematic, Night & Neon, Black & White, and Toned & Alt Process
(sepia, cyanotype, selenium, platinum, tintype, lith, duotone and infrared). In the style panel
(⌥⌘S) you can search styles, collapse families, and star favorites. The first nine favorites get ⌃1–⌃9. Styles are JSON
files in `Sources/PhotoshipCore/Resources/styles/` (see
[specs/002-genre-style-library](specs/002-genre-style-library/spec.md)).

## Culling a camera card

Open the card's photo folder (e.g. `DCIM/100_FUJI`). RAW+JPEG shots show as one photo marked
**RAW+J**; RAW-only shots show too. Open a photo and press **Delete**, then **Return** to confirm:
it goes to the Trash with its RAW file and the next photo is already on screen. In the grid,
Delete trashes the selection and selects the next photo. ⌘Z puts photos back. Files trashed on a
card stay in the card's Trash until you empty the Trash.

## Dev Requirements

- An Apple Silicon Mac on macOS 14 or later.
- A Swift 6 toolchain. The Command Line Tools are enough (`xcode-select --install`); Xcode is optional.

## Build, test and run

Run:
swift run Photoship

Build and test:
```sh
swift build                          # debug build of every target
swift test                           # automated tests
scripts/bundle-app.sh                # release build → build/Photoship.app (sandboxed, ad-hoc signed)
open build/Photoship.app
```

## Performance benchmark

```sh
swift run -c release photoship-bench --generate   # first run creates a 1,000-photo test folder
swift run -c release photoship-bench --folder ~/Pictures/SomeFolder
```

It exits with status 1 if any budget is missed by more than 10%. See
[contracts/benchmark-cli.md](specs/001-photo-style-viewer/contracts/benchmark-cli.md).

## Project layout

| Path | What it is |
|---|---|
| `Sources/PhotoshipCore/` | All logic (scanning, thumbnails, styles, export, persistence), no UI |
| `Sources/PhotoshipCore/Resources/styles/` | The built-in styles as JSON |
| `Sources/Photoship/` | The SwiftUI/AppKit app |
| `Sources/photoship-bench/` | Performance harness |
| `Tests/PhotoshipCoreTests/` | swift-testing tests, fixtures and style reference images |
| `specs/` | Spec Kit feature specs, plans and tasks |
| `.specify/memory/constitution.md` | Project principles |

## Validating a change

Follow [quickstart.md](specs/001-photo-style-viewer/quickstart.md): automated checks, manual
scenarios for each user story, and the UI performance checks.

To update style reference images after an intended change to a look:

```sh
PHOTOSHIP_UPDATE_REFERENCES=1 swift test --filter StyleRendererTests
```

Then review the changed PNGs in `Tests/PhotoshipCoreTests/Fixtures/references/` before committing.

## Building without Xcode: two workarounds

- In recent SDKs, SwiftUI's `@State` is a macro whose plugin ships only with Xcode. The app uses
  `@ViewState` (`Sources/Photoship/Support/ViewState.swift`) instead.
- With the Command Line Tools only, the build system sometimes drops the swift-testing macro plugin;
  `Package.swift` passes its path explicitly in that setup.

## License

MIT. See [LICENSE](LICENSE).
