# Photoship

A fast, offline macOS app for browsing a folder of photos and applying film-inspired styles
(Vivid, Nostalgic, Natural, Soft Portrait, Cool Matte, Golden Hour, Monochrome, Sepia). Your
originals are never changed: styled photos are exported as new JPEG files.

- Opens any local folder (JPEG, PNG, HEIC/HEIF, TIFF) in a thumbnail grid and a zoomable viewer.
- Try styles instantly, hold `\` to compare with the original, adjust strength from 0 to 100.
- Apply a style to many photos at once and export full-resolution copies with metadata kept.
- No account, no network, nothing leaves your Mac.

## Requirements

- An Apple Silicon Mac on macOS 14 or later.
- A Swift 6 toolchain. The Command Line Tools are enough (`xcode-select --install`); Xcode is optional.

## Build, test and run

```sh
swift build                          # debug build of every target
swift test                           # automated tests
scripts/bundle-app.sh                # release build → build/Photoship.app (sandboxed, ad-hoc signed)
open build/Photoship.app
```

`swift run Photoship` launches an unbundled, unsandboxed debug build for development.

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
