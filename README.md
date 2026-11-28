## Gallery

Photos appear in a timeline: grouped by the day they were taken, newest first, uncropped, in rows
that fill the window. Zoom between Large, Medium and Small days, then Week, Month and Year overviews,
by pinching, with ⌘= and ⌘−, with ⌘1–⌘6, or with the toolbar's size and Day / Week / Month / Year
controls. A scrubber on the right edge jumps through years and months. Hover a
photo and click its circle to select it, or click a day's circle to select the whole day; the
selection bar offers Styles and Export. Click a photo to view it: ‹ › (or ← →) step through,
ⓘ (⌘I) opens an Info panel with the date, camera settings, file and location, and ✕ or Esc goes
back. Double-click a photo to open it in a separate window in
every style at once; pick the ones you like and export them, or apply one to the photo.
Double-click a style there to check it full size, with a slider on the photo to compare it with
the original (← → for the next style, Esc or ✕ to go back). See [specs/003-timeline-gallery](specs/003-timeline-gallery/spec.md).

## Styles

85 built-in photographic styles, grouped by look into 14 families: Clean & Natural, Vibrant &
Bold, Bright & Airy, Soft & Dreamy, Warm & Golden, Cool & Icy, Dark & Moody, Matte & Faded,
Color Film, Retro Cameras, Cinematic, Night & Neon, Black & White, and Toned & Alt Process
(sepia, cyanotype, selenium, platinum, tintype, lith, duotone and infrared). In the style panel
(⌥⌘S) you can search styles, collapse families, and star favorites. The first nine favorites get ⌃1–⌃9. Styles are JSON
files in `Sources/PhotoshipCore/Resources/styles/` (see
[specs/002-genre-style-library](specs/002-genre-style-library/spec.md)).

## Requirements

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
