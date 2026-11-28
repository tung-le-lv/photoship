# Implementation Plan: Photo Style Viewer

**Branch**: `001-photo-style-viewer` | **Date**: 2026-11-28 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/001-photo-style-viewer/spec.md`

## Summary

Photoship is a native macOS app. The user opens a folder of photos, browses them in a fast
thumbnail grid and a viewer, previews built-in film-inspired styles (Vivid, Nostalgic, and
others) with a strength control, applies styles to many photos at once, and exports styled
copies as new JPEG files. Originals are never touched.

The approach: Swift 6 with a SwiftUI shell and AppKit for the grid. ImageIO handles decoding,
thumbnails, and metadata. A single Core Image pipeline is driven by JSON style definitions,
compiled into 3D LUTs, plus resolution-independent grain and vignette. Everything is built with
SwiftPM, so the Command Line Tools are enough. Rationale for each choice is in
[research.md](research.md).

## Technical Context

**Language/Version**: Swift 6.4 toolchain, Swift 6 language mode (strict concurrency)

**Primary Dependencies**: Apple system frameworks only: SwiftUI, AppKit, ImageIO, Core Image
(Metal-backed), CoreServices (FSEvents), CryptoKit, UniformTypeIdentifiers. No third-party
packages.

**Storage**: Codable JSON files in `~/Library/Application Support/<bundle-id>/` for settings,
recent-folder bookmarks, per-folder metadata indexes, and style assignments. A JPEG thumbnail
cache in `~/Library/Caches/<bundle-id>/`. See [contracts/app-data.md](contracts/app-data.md).

**Testing**: swift-testing via `swift test`, including reference-image tests for every style
(research R11). The `photoship-bench` executable verifies performance budgets (R14).

**Target Platform**: macOS 14 Sonoma or later on Apple Silicon (primary and required). Intel
Macs are not tested. Windows and Linux are out of scope (see Complexity Tracking).

**Project Type**: desktop-app (single SwiftPM package: core library, app executable, benchmark
executable, tests)

**Performance Goals**: Constitution III / SC-001 to SC-005, on an Apple Silicon Mac with 8 GB
memory and a folder of 1,000 × 24 MP JPEGs:

| Interaction | Budget |
|---|---|
| First grid screen | ≤ 1 s cold, ≤ 300 ms warm |
| Grid scrolling | 60 fps, blank tiles for no more than 200 ms |
| Viewer open | ≤ 200 ms |
| Style switch | ≤ 150 ms |
| Single 24 MP export | ≤ 2 s |
| 100-photo export | < 60 s |

**Constraints**:
- Fully offline: the sandbox has no network entitlement.
- No writes inside source folders except export files the user asks for.
- UI thread is never blocked for more than 50 ms.
- Memory bounded regardless of folder size; at most 4 full-resolution images in flight.
- Preview and export match within the reference tolerance (mean ≤ 0.5, max ≤ 3 per 8-bit
  channel).

**Scale/Scope**:
- Folders up to 10,000+ photos and individual photos up to 100 MP.
- 9 built-in styles.
- About 5 screens: empty state, grid, viewer with style panel, export sheet, and export summary.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

Checked against Constitution v1.0.0.

| Rule | Status | How this plan complies |
|---|---|---|
| **I. Local-first desktop**: opens local folders, no account | ✅ Pass | Native macOS app opens folders through `NSOpenPanel` (R1, R9) |
| I. All core features offline; no data leaves the machine | ✅ Pass | No networking code or dependencies; the sandbox has no `network.client` entitlement (R9) |
| **II. Originals never modified**: sources read-only | ✅ Pass | Sources are opened only through `CGImageSourceCreateWithURL`; no write API is pointed at a source path. A test covers this (R9, SC-007) |
| II. Exports are new files; never overwrite | ✅ Pass | Temp file + `renamex_np(RENAME_EXCL)` + numbered suffix (R12, [export-output.md](contracts/export-output.md)) |
| II. Style changes undoable until export | ✅ Pass | `UndoManager` covers apply, strength, and remove, including batch actions (R13) |
| II. App data outside photo folders | ✅ Pass | Application Support and Caches only (R5, R13, [app-data.md](contracts/app-data.md)) |
| **III. Performance budgets** | ✅ Pass (design) | Downsampled ImageIO thumbnails, embedded thumbnails, two-level cache (R4, R5); recycling `NSCollectionView` (R7); LUT-baked pipeline (R6); parallel export (R12). Verified by `photoship-bench` (R14) |
| III. Work off the UI thread; grid never decodes full res; previews at screen res; bounded memory | ✅ Pass | Swift concurrency for all decode, render, and export work; size-capped `NSCache`; a full-res decode limit of 4 (R4, R5, R12) |
| III. Benchmark before landing budgeted changes; >10% regression blocks | ✅ Pass | `photoship-bench` exits non-zero on a >10% miss (R14); run as described in [quickstart.md](quickstart.md) |
| **IV. Styles are deterministic data** | ✅ Pass | JSON definitions ([style-definition.schema.json](contracts/style-definition.schema.json)); one pipeline for thumbnail, preview, and export; seeded grain; no per-style code (R6) |
| **V. Pragmatic testing**: pipeline, styles, file handling, regressions | ✅ Pass | Reference-image tests per style, preview/export parity test, folder-scan, read-only, and export naming and collision tests (R11). UI is tested manually through quickstart |
| **Platform**: macOS primary; framework must not rule out Win/Linux without justification | ⚠️ Justified | Apple frameworks rule out Windows and Linux. Justified in Complexity Tracking below |
| Platform: honor input color profiles; embed sRGB on export | ✅ Pass | ImageIO and Core Image color management; sRGB output with embedded profile (R4, R12) |
| Platform: preserve EXIF; explicit GPS strip option | ✅ Pass | Metadata copied; "Remove location" option (R12) |
| Platform: original style names and recipes | ✅ Pass | Original names and parameters (R15) |
| **Workflow**: build and tests pass before push; benchmarks for budgeted areas | ✅ Pass | `swift build` + `swift test` + `photoship-bench` documented in quickstart |

**Gate result (pre-research)**: PASS. One justified deviation is recorded below.

**Gate result (post-design re-check)**: PASS. The data model, contracts, and quickstart introduce
no new violations. The design keeps all writes to (a) Application Support, (b) Caches, and (c)
the user-chosen export destination, as specified in [contracts/app-data.md](contracts/app-data.md)
and [contracts/export-output.md](contracts/export-output.md).

## Project Structure

### Documentation (this feature)

```text
specs/001-photo-style-viewer/
├── plan.md              # This file
├── research.md          # Phase 0: decisions R1–R15
├── data-model.md        # Phase 1: entities, validation, state machines
├── quickstart.md        # Phase 1: build, run, and validation guide
├── contracts/
│   ├── ui-commands.md                # Menus, shortcuts, and selection behavior
│   ├── style-definition.schema.json  # JSON Schema for built-in style files
│   ├── export-output.md              # Export naming, format, metadata, atomicity
│   ├── app-data.md                   # Files the app writes and their formats
│   └── benchmark-cli.md              # photoship-bench interface and budgets
├── checklists/
│   └── requirements.md  # Spec quality checklist
└── tasks.md             # Phase 2 output (/speckit-tasks, not created here)
```

### Source Code (repository root)

```text
Package.swift                         # SwiftPM: PhotoshipCore, Photoship, photoship-bench, tests

Sources/
├── PhotoshipCore/                    # No UI imports; everything testable headlessly
│   ├── Library/
│   │   ├── SupportedFormats.swift    # JPEG, PNG, HEIC/HEIF, TIFF by UTType
│   │   ├── FolderScanner.swift       # Lists photos directly in a folder
│   │   ├── PhotoMetadataReader.swift # Header-only properties via ImageIO
│   │   ├── FolderWatcher.swift       # FSEvents, debounced diff, rename matching
│   │   └── PhotoSorter.swift
│   ├── Imaging/
│   │   ├── ImageLoader.swift         # Downsampled and full-res decode
│   │   ├── ThumbnailService.swift    # Memory + disk cache, prefetch
│   │   └── ThumbnailDiskCache.swift
│   ├── Styles/
│   │   ├── StyleDefinition.swift     # Codable model matching the schema
│   │   ├── StyleCatalog.swift        # Loads and validates bundled styles
│   │   ├── LUTBuilder.swift          # Adjustment chain → 64³ color cube
│   │   ├── StyleRenderer.swift       # LUT + grain + vignette + strength mix
│   │   └── RenderContext.swift       # Shared Metal-backed CIContext
│   ├── Export/
│   │   ├── ExportService.swift       # Task group, cancellation, progress
│   │   ├── ExportNaming.swift        # Name, suffix, and RENAME_EXCL commit
│   │   └── ExportMetadata.swift      # EXIF/GPS copy, orientation reset
│   ├── Persistence/
│   │   ├── AppDataStore.swift        # Atomic, debounced JSON writes
│   │   ├── FolderStateStore.swift    # Metadata index + style assignments
│   │   └── BookmarkStore.swift       # Security-scoped bookmarks
│   └── Resources/styles/*.json       # 8 style files (Original needs no file)
├── Photoship/                        # The app
│   ├── PhotoshipApp.swift            # @main, scenes, commands
│   ├── AppModel.swift                # @Observable app and folder state, UndoManager
│   ├── Folder/EmptyStateView.swift
│   ├── Grid/PhotoGridView.swift      # NSCollectionView wrapper
│   ├── Grid/PhotoGridItem.swift
│   ├── Viewer/PhotoViewerView.swift
│   ├── Viewer/ZoomableImageView.swift
│   ├── Styles/StylePanelView.swift   # List, mini-previews, strength slider
│   ├── Export/ExportSheet.swift
│   ├── Export/ExportSummaryView.swift
│   └── Diagnostics/Signposts.swift   # os_signpost + debug FPS overlay
└── photoship-bench/
    └── main.swift

Tests/
└── PhotoshipCoreTests/
    ├── Library/                      # Scanning, formats, sorting, rename matching
    ├── Styles/                       # Schema validation, reference images, parity, strength 0
    ├── Export/                       # Naming, collisions, atomicity, metadata, GPS strip
    ├── Safety/                       # Sources byte-identical after full workflow
    ├── Support/ImageComparison.swift # Tolerance comparison + reference updating
    └── Fixtures/                     # Generated charts and ramps, CC0 photos, reference PNGs

Support/
├── Info.plist                        # Bundle id, document types, minimum OS
└── Photoship.entitlements            # App Sandbox, user-selected read-write, bookmarks

scripts/
├── bundle-app.sh                     # swift build -c release → build/Photoship.app (ad-hoc signed)
└── make-fixtures.swift               # Generates synthetic test fixtures
```

**Structure Decision**: One SwiftPM package at the repository root with three products.
`PhotoshipCore` holds all logic with no UI imports, so it is covered by `swift test` and used by
both the app and the benchmark. `Photoship` is the thin SwiftUI/AppKit app. `photoship-bench` is
the performance harness. This keeps the tested surface (Constitution V) separate from UI code,
which is verified manually.

## Implementation Notes

Discovered during implementation with only the Command Line Tools installed (no Xcode):

- **SwiftUI `@State`**: in the macOS 27 SDK, `@State` is a macro whose plugin ships only with
  Xcode. The app uses `@ViewState` (`Sources/Photoship/Support/ViewState.swift`, backed by
  `@StateObject`), and the app model is owned by the app delegate. Every other property wrapper
  works.
- **swift-testing macros**: the swiftbuild backend's explicit-module scan sometimes omits the
  `TestingMacros` plugin. When the Command Line Tools are the toolchain, `Package.swift` passes
  `-plugin-path` to the test target.
- **Debug launch arguments** (`Sources/Photoship/Diagnostics/DebugLaunch.swift`, debug builds
  only): scripted smoke runs can open a folder, apply a style, export, and render the window to
  a PNG without screen-recording permission.

## Complexity Tracking

> **Fill ONLY if Constitution Check has violations that must be justified**

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| Apple-only frameworks (SwiftUI, AppKit, ImageIO, Core Image) rule out Windows and Linux (Platform & Product Constraints) | macOS is the required target. ImageIO and Core Image provide HEIC decoding, color management, EXIF write-back, and GPU processing out of the box, which is the most reliable route to Constitution III budgets | Tauri or Electron with cross-platform imaging (libheif, LittleCMS, wgpu) would need several native C dependencies and custom GPU code to match the budgets on the primary platform, for platforms that are optional. Mitigation: `PhotoshipCore` keeps style definitions as portable JSON and isolates all Apple imaging calls in `Imaging/`, `Styles/LUTBuilder` and `Styles/StyleRenderer`, so a future port reuses styles, naming rules, and data formats |
