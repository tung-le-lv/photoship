---

description: "Task list for Photo Style Viewer"
---

# Tasks: Photo Style Viewer

**Input**: Design documents from `/specs/001-photo-style-viewer/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md),
[data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: Included where the constitution requires them (Principle V): the style pipeline and every
built-in style, file handling (scanning, formats, read-only originals, export naming and
collisions), persistence, and the originals-untouched safety check. UI layout and glue code have no
automated tests. They are verified by the manual scenarios in [quickstart.md](quickstart.md).
Testing is pragmatic, not test-first: within a phase, write each test task alongside or right after
the implementation it covers, and make it pass before the phase checkpoint.

**Organization**: Tasks are grouped by user story so that each story can be implemented and
validated as an increment.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: Which user story the task belongs to (US1 to US4)
- Paths are relative to the repository root and follow the layout in [plan.md](plan.md#source-code-repository-root)

## Path Conventions

- `Sources/PhotoshipCore/`: all logic, with no UI imports (tested by `swift test`)
- `Sources/Photoship/`: the SwiftUI/AppKit app
- `Sources/photoship-bench/`: the performance harness ([contracts/benchmark-cli.md](contracts/benchmark-cli.md))
- `Tests/PhotoshipCoreTests/`: swift-testing tests and fixtures

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: A buildable SwiftPM package, an app bundle, and test fixtures.

- [X] T001 Create `Package.swift` with swift-tools-version 6.0, `platforms: [.macOS(.v14)]`, Swift 6
  language mode, and four targets: library `PhotoshipCore` (resources `.copy("Resources/styles")`),
  executable `Photoship` (depends on PhotoshipCore), executable `photoship-bench` (depends on
  PhotoshipCore), and test target `PhotoshipCoreTests` (resources `.copy("Fixtures")`). See
  research R1, R2, and R3. No third-party dependencies.
- [X] T002 Create minimal placeholder sources so every target builds:
  - `Sources/PhotoshipCore/PhotoshipCore.swift`
  - `Sources/PhotoshipCore/Resources/styles/.gitkeep`
  - `Sources/Photoship/PhotoshipApp.swift`: an `@main` SwiftUI App with one empty window
  - `Sources/photoship-bench/main.swift`
  - `Tests/PhotoshipCoreTests/SmokeTests.swift`: one passing `@Test`
  - `Tests/PhotoshipCoreTests/Fixtures/.gitkeep`

  Confirm that `swift build` and `swift test` succeed.
- [X] T003 [P] Create `.gitignore` ignoring `.build/`, `build/`, `.swiftpm/`, `*.xcuserstate`, and `DerivedData/`.
- [X] T004 [P] Create `Support/Info.plist` with:
  - `CFBundleIdentifier` `app.photoship.Photoship`
  - `CFBundleName` and `CFBundleExecutable` `Photoship`
  - `LSMinimumSystemVersion` 14.0
  - `NSHighResolutionCapable` true
  - `LSApplicationCategoryType` `public.app-category.photography`
  - a version string
- [X] T005 [P] Create `Support/Photoship.entitlements` with `com.apple.security.app-sandbox`,
  `com.apple.security.files.user-selected.read-write`, and
  `com.apple.security.files.bookmarks.app-scope`. There must be no network entitlement (research R9,
  Constitution I).
- [X] T006 Create `scripts/bundle-app.sh` (executable, `set -euo pipefail`). It:
  - runs `swift build -c release`;
  - assembles `build/Photoship.app/Contents/{MacOS,Resources}`;
  - copies the binary, `Support/Info.plist`, and every SwiftPM resource bundle
    (`*.bundle` from `.build/release/`) into `Contents/Resources`;
  - ad-hoc signs with `codesign --force --sign - --entitlements Support/Photoship.entitlements`.

  A `--no-sandbox` flag signs without entitlements. Depends on T001, T004, and T005.
- [X] T007 [P] Create `scripts/make-fixtures.swift`, a script run with `swift scripts/make-fixtures.swift`
  that writes into `Tests/PhotoshipCoreTests/Fixtures/`:
  - `charts/`: a 1024 px 24-patch color chart, a gray ramp, and a skin-tone patch set (sRGB PNG);
    and two synthetic photo-like gradient scenes as 1024 px JPEG (research R11)
  - `formats/`: one each of JPEG, PNG, HEIC, and TIFF, plus a Display P3 JPEG
  - `metadata/`: a JPEG with EXIF orientation 6; a JPEG with EXIF `DateTimeOriginal`, TIFF
    `Model`, and GPS; a JPEG with only TIFF `DateTime`; and a PNG with no dates
  - `folder-sample/`: a mix of supported photos, a `.txt` file, a hidden `.hidden.jpg`, a
    `subfolder/` containing a photo, and a `broken.jpg` that contains text

  Then run it and commit the outputs.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Shared models, persistence, decoding, rendering context, the app shell, and the
benchmark harness that every story builds on.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

- [X] T008 [P] Define the core value types in `Sources/PhotoshipCore/Library/Models.swift`. All
  are `Sendable`, and persisted ones are `Codable`.
  - Identifiers: `FolderID`, `PhotoID`, and `StyleID`.
  - Enums: `SortOrder` (data-model.md `PhotoFolder.sortOrder`), `ThumbnailSize`
    (`PhotoFolder.thumbnailSize`), `FolderAvailability` (`PhotoFolder.availability`),
    `PhotoFormat` (`Photo.format`), and `PhotoLoadState` (`Photo.loadState`).
  - `struct Photo` with every field from data-model.md: `Photo.id`, `Photo.fileID`,
    `Photo.fileName`, `Photo.format`, `Photo.fileSize`, `Photo.modifiedAt`, `Photo.captureDate`,
    `Photo.pixelWidth`, `Photo.pixelHeight`, `Photo.orientation`, `Photo.colorSpaceName`,
    `Photo.cameraModel`, and `Photo.loadState`. Include a computed `Photo.sortDate`.
  - `struct PhotoFolder` (data-model.md `PhotoFolder.*`).
- [X] T009 [P] Implement `SupportedFormats` in `Sources/PhotoshipCore/Library/SupportedFormats.swift`.
  It maps UTType conformance (`public.jpeg`, `public.png`, `public.heic`, `public.heif`,
  `public.tiff`) to `PhotoFormat`, and rejects hidden files, per the validation rules for
  data-model.md `Photo.format` (FR-002).
- [X] T010 [P] Implement `AppDataStore` in `Sources/PhotoshipCore/Persistence/AppDataStore.swift`.
  It provides generic Codable load and save for files carrying `schemaVersion`, following
  [contracts/app-data.md](contracts/app-data.md#write-rules):
  - sorted-key UTF-8 JSON with `.atomic` writes;
  - debounced at most one write per second per file, plus `flushAll()`;
  - a newer `schemaVersion` makes the file read-only;
  - corrupt JSON is renamed to `<name>.corrupt-<timestamp>.json` and replaced with defaults;
  - an injectable root directory, defaulting to `Application Support/app.photoship.Photoship/`.
- [X] T011 [P] Implement `RenderContext` in `Sources/PhotoshipCore/Styles/RenderContext.swift`:
  - one shared Metal-backed `CIContext` with a linear extended-sRGB working space and intermediate
    caching (research R6);
  - helpers to render a `CIImage` to `CGImage` in sRGB or Display P3.
- [X] T012 [P] Implement `ImageLoader` in `Sources/PhotoshipCore/Imaging/ImageLoader.swift`
  (research R4). It is async and throws typed errors (`unreadable`, `missing`).
  - **Downsampled decode** via `CGImageSourceCreateThumbnailAtIndex` with:
    - `ThumbnailMaxPixelSize`;
    - `CreateThumbnailFromImageIfAbsent`, so embedded thumbnails are preferred when they are big
      enough;
    - `CreateThumbnailWithTransform`, which honors data-model.md `Photo.orientation`;
    - `ShouldCacheImmediately`.
  - **Full-resolution decode** with orientation applied.
  - Both decodes keep the embedded color profile (FR-008).
- [X] T013 [P] Add logging and signposts:
  - `Sources/PhotoshipCore/Diagnostics/Log.swift`: `os.Logger` categories for library, imaging,
    styles, export, and persistence.
  - `Sources/Photoship/Diagnostics/Signposts.swift`: `OSSignposter` intervals `FolderOpen` and
    `StylePreview`, as used in [quickstart.md](quickstart.md#ui-performance-checks-constitution-iii).
- [X] T014 [P] Create the test helpers in `Tests/PhotoshipCoreTests/Support/ImageComparison.swift`:
  - convert any `CGImage` to 8-bit sRGB RGBA;
  - compare two images with a mean ≤ 0.5 and max ≤ 3 per-channel tolerance (research R11),
    with failure messages reporting both statistics;
  - load and save reference PNGs under `Fixtures/references/`, rewriting them when
    `PHOTOSHIP_UPDATE_REFERENCES=1`;
  - load fixtures via `Bundle.module`, and provide a temporary-directory helper.
- [X] T015 [P] Write `AppDataStore` tests in `Tests/PhotoshipCoreTests/Persistence/AppDataStoreTests.swift`:
  round-trip, atomic replace, a corrupt file renamed and defaulted, a file with a newer
  `schemaVersion` never overwritten, and debounced writes flushed by `flushAll()`.
- [X] T016 [P] Write `ImageLoader` tests in `Tests/PhotoshipCoreTests/Imaging/ImageLoaderTests.swift`:
  the orientation-6 fixture decodes upright with swapped dimensions; the downsampled result is
  within the max pixel size; the Display P3 fixture keeps its color space; `broken.jpg` throws
  `unreadable`.
- [X] T017 Create the app shell:
  - `Sources/Photoship/PhotoshipApp.swift`: an `@main` with a single main window and a commands
    builder that later tasks extend.
  - `Sources/Photoship/AppModel.swift`: an `@MainActor @Observable` class holding the current
    folder, app settings, navigation state (grid or viewer), and the window's `UndoManager`.
  - Inject `AppModel` into the environment.
- [X] T018 Implement the benchmark harness in `Sources/photoship-bench/main.swift` and
  `Sources/photoship-bench/Harness.swift`, following [contracts/benchmark-cli.md](contracts/benchmark-cli.md):
  - **Options**: `--generate`, `--folder`, `--runs`, `--json`, and `--only`.
  - **`--generate`**: creates 1,000 × 24 MP synthetic JPEGs with varied EXIF dates in
    `~/Library/Caches/photoship-bench/folder-1000/`.
  - **Metrics**: a metric registry, so later tasks add metrics in separate files; the median of
    the runs is reported.
  - **Output**: a table plus JSON, the machine-info notice, and exit codes 0, 1 (a miss over 10%),
    and 2.

**Checkpoint**: `swift build` and `swift test` pass. The app launches to an empty window. The
benchmark runs with no metrics.

---

## Phase 3: User Story 1 - Browse and view photos from a folder (Priority: P1) 🎯 MVP

**Goal**: Open a local folder, see its photos in a fast thumbnail grid, view any photo large,
navigate with the keyboard, and reopen recent folders. Covers FR-001 to FR-010.

**Independent Test**: Open `Tests/PhotoshipCoreTests/Fixtures/folder-sample/` and a real folder.
Only supported photos appear, sorted oldest first. `broken.jpg` shows as "Can't open". Photos open
upright with their info. ←/→ and Esc work. Relaunch reopens the folder. Adding or renaming a file
in Finder updates the grid within 5 s. This is Scenario A in [quickstart.md](quickstart.md).

### Tests for User Story 1

- [X] T019 [P] [US1] Write `Tests/PhotoshipCoreTests/Library/FolderScannerTests.swift` using
  `folder-sample/`:
  - only supported formats are returned, decided by UTType, not by extension;
  - `.txt`, `.hidden.jpg`, and `subfolder/` contents are excluded (data-model.md `PhotoFolder.photos`);
  - an empty folder returns an empty list;
  - an unreadable folder maps to `.accessDenied`, and a missing folder to `.missing`
    (data-model.md `PhotoFolder.availability`).
- [X] T020 [P] [US1] Write `Tests/PhotoshipCoreTests/Library/PhotoMetadataReaderTests.swift`:
  - data-model.md `Photo.captureDate` falls back from EXIF `DateTimeOriginal`, to TIFF
    `DateTime`, to nil;
  - `Photo.pixelWidth` and `Photo.pixelHeight` are reported after orientation;
  - `Photo.cameraModel` and `Photo.colorSpaceName` are read;
  - `broken.jpg` yields `Photo.loadState == .unreadable`.
- [X] T021 [P] [US1] Write `Tests/PhotoshipCoreTests/Library/PhotoSorterTests.swift`:
  - all three data-model.md `PhotoFolder.sortOrder` values work;
  - `Photo.sortDate` falls back to `Photo.modifiedAt`;
  - ties break by `Photo.fileName` using localized standard compare, so the order is stable.
- [X] T022 [P] [US1] Write `Tests/PhotoshipCoreTests/Imaging/ThumbnailDiskCacheTests.swift`:
  - the cache key changes when data-model.md `Photo.fileSize` or `Photo.modifiedAt` changes;
  - a second request is served from disk without decoding;
  - LRU eviction happens at a small injected size cap;
  - files are sharded into `<aa>/` subfolders ([contracts/app-data.md](contracts/app-data.md#thumbnail-cache)).
- [X] T023 [P] [US1] Write `Tests/PhotoshipCoreTests/Persistence/FolderStateStoreTests.swift`:
  - data-model.md `PhotoFolder.id` stays the same after the folder is renamed on the same volume;
  - a metadata index entry is reused only when `Photo.fileSize` and `Photo.modifiedAt` match;
  - `PhotoFolder.sortOrder` and `PhotoFolder.thumbnailSize` round-trip;
  - unknown JSON keys, including `assignments`, are preserved.
- [X] T024 [P] [US1] Write `Tests/PhotoshipCoreTests/Persistence/AppSettingsTests.swift`:
  - data-model.md `AppSettings.recentFolders` is ordered most recent first, capped at 10, and
    deduplicated by folder ID;
  - `AppSettings.lastFolderID` is updated on open;
  - a `RecentFolder.bookmark` that no longer resolves is reported unavailable.
- [X] T025 [P] [US1] Write `Tests/PhotoshipCoreTests/Library/FolderWatcherTests.swift` using a
  temporary folder: adding, removing, and renaming a photo each produce a diff within 5 s
  (SC-010), and a rename is reported as a rename matched by data-model.md `Photo.fileID`, not as
  remove plus add.

### Implementation for User Story 1

- [X] T026 [P] [US1] Implement `FolderScanner` in `Sources/PhotoshipCore/Library/FolderScanner.swift`:
  - list the folder's direct children (no recursion), reading resource keys for file ID, size,
    modification date, content type, directory, and hidden;
  - filter through `SupportedFormats` (data-model.md `PhotoFolder.photos`, `Photo.fileID`);
  - map POSIX and Cocoa errors to data-model.md `PhotoFolder.availability`.
- [X] T027 [P] [US1] Implement `PhotoMetadataReader` in `Sources/PhotoshipCore/Library/PhotoMetadataReader.swift`:
  - read headers only, using `CGImageSourceCopyPropertiesAtIndex` with `ShouldCache = false`;
  - fill data-model.md `Photo.captureDate`, `Photo.pixelWidth`, `Photo.pixelHeight`,
    `Photo.orientation`, `Photo.cameraModel`, and `Photo.colorSpaceName`;
  - set `Photo.loadState` to `.ready` or `.unreadable`;
  - provide a batch API with concurrency bounded to the active processor count.
- [X] T028 [P] [US1] Implement `PhotoSorter` in `Sources/PhotoshipCore/Library/PhotoSorter.swift`
  for data-model.md `PhotoFolder.sortOrder`, using `Photo.sortDate` with the `Photo.fileName`
  tie-break (FR-003).
- [X] T029 [P] [US1] Implement `ThumbnailDiskCache` in `Sources/PhotoshipCore/Imaging/ThumbnailDiskCache.swift`,
  following [contracts/app-data.md](contracts/app-data.md#thumbnail-cache):
  - a SHA-256 key over path, data-model.md `Photo.fileSize`, `Photo.modifiedAt`, and max pixel
    size;
  - JPEG files at quality 0.8, sharded into `<aa>/` subfolders;
  - a 2 GB LRU cap (injectable), with `enforceLimit()`.
- [X] T030 [US1] Implement `ThumbnailService` in `Sources/PhotoshipCore/Imaging/ThumbnailService.swift`
  (depends on T012 and T029). It:
  - keeps an `NSCache` whose cost limit is about 3 screens of tiles;
  - provides `thumbnail(for:size:)` with a max pixel size of tile size × backing scale, capped at
    512 px;
  - provides prefetch and cancel-by-PhotoID APIs;
  - accepts an optional image transform hook that US2 uses for styled thumbnails;
  - leaves a photo with data-model.md `Photo.loadState == .unreadable` in that state when its
    decode fails.
- [X] T031 [US1] Implement `FolderStateStore` in `Sources/PhotoshipCore/Persistence/FolderStateStore.swift`
  using `AppDataStore`, with the `folders/<folderID>.json` format from [contracts/app-data.md](contracts/app-data.md#foldersfolderidjson):
  - compute data-model.md `PhotoFolder.id` from the volume UUID and folder file ID;
  - store the metadata index keyed by `Photo.id`, reused only when size and mtime match;
  - store `PhotoFolder.sortOrder` and `PhotoFolder.thumbnailSize`;
  - carry the `assignments` object through unchanged, for US2.
- [X] T032 [P] [US1] Implement app settings and bookmarks:
  - `Sources/PhotoshipCore/Persistence/AppSettings.swift`: `AppSettings` and `RecentFolder`
    models persisted to `settings.json`, covering data-model.md `AppSettings.recentFolders`
    (most recent first, capped at 10), `AppSettings.lastFolderID`, and `RecentFolder.bookmark`.
  - `Sources/PhotoshipCore/Persistence/BookmarkStore.swift`: create and resolve security-scoped
    bookmarks, refresh stale bookmarks, and pair `startAccessingSecurityScopedResource` with its
    stop call.
- [X] T033 [US1] Implement `FolderWatcher` in `Sources/PhotoshipCore/Library/FolderWatcher.swift`
  (depends on T026). It:
  - uses an FSEvents stream with file-level events, root-change watching, and 0.5 s latency;
  - debounces a rescan that diffs against the current list into inserts, removals, and renames,
    matching renames by data-model.md `Photo.fileID`;
  - emits root-gone and root-back events for data-model.md `PhotoFolder.availability` (research R10).
- [X] T034 [US1] Implement `FolderSession` in `Sources/PhotoshipCore/Library/FolderSession.swift`
  (depends on T026 to T028, T031, and T033). It is an actor that runs open(url): `scanning` → scan
  → reuse the metadata index or read headers → sort → `available`.
  - Transitions follow the data-model.md `PhotoFolder.availability` state machine.
  - Watcher diffs are applied as they arrive.
  - Ordered snapshots are published through an `AsyncStream`.
  - A changed size or mtime resets data-model.md `Photo.loadState` to `.pending`.
- [X] T035 [US1] Add the folder lifecycle to `AppModel` in `Sources/Photoship/AppModel.swift`:
  - choose a folder with `NSOpenPanel` (directories only);
  - create a bookmark and update the recent list;
  - reopen data-model.md `AppSettings.lastFolderID` at launch;
  - persist sort and size changes;
  - wrap open in a `FolderOpen` signpost;
  - flush `AppDataStore` on quit.
- [X] T036 [P] [US1] Create the folder state views:
  - `Sources/Photoship/Folder/EmptyStateView.swift`: the no-folder state with Open Folder; an
    empty-folder state that lists supported types; and an access-denied state with "Choose Folder
    Again".
  - `Sources/Photoship/Folder/FolderStatusBanner.swift`: shows "folder unavailable" and dims the
    grid while `.missing`.
- [X] T037 [US1] Implement the grid in `Sources/Photoship/Grid/PhotoGridView.swift` and
  `Sources/Photoship/Grid/PhotoGridItem.swift` (research R7):
  - an `NSCollectionView` wrapped in `NSViewRepresentable`, with a flow layout for the three
    data-model.md `PhotoFolder.thumbnailSize` values;
  - a diffable data source that applies `FolderSession` snapshots;
  - per-item asynchronous thumbnail loading, cancelled on reuse, plus prefetch about 2 screens
    ahead;
  - a "Can't open" placeholder for `Photo.loadState == .unreadable`;
  - single selection, with arrow-key focus;
  - Return, Space, or double-click opens the viewer.
- [X] T038 [US1] Implement the viewer in `Sources/Photoship/Viewer/PhotoViewerView.swift` and
  `Sources/Photoship/Viewer/ZoomableImageView.swift` (research R8):
  - fit to window from a screen-sized decode;
  - 1:1 zoom that loads full resolution in the background, with a progress indicator, plus pan;
  - an info overlay showing file name, capture date, dimensions, and camera (FR-006);
  - ←/→ to move through photos in grid order;
  - Esc returns to the grid with the photo focused and scrolled into view.
- [X] T039 [US1] Add the US1 commands in `Sources/Photoship/Commands/AppCommands.swift`, following
  [contracts/ui-commands.md](contracts/ui-commands.md#menu-commands):
  - File: Open Folder… (⌘O) and Open Recent (10 items plus Clear Menu, with unavailable entries
    marked);
  - View: Sort By;
  - View: Thumbnail Size (⌘1, ⌘2, ⌘3);
  - View: Actual Size (⌘0) and Zoom to Fit (⌘9).
- [X] T040 [P] [US1] Add the `scan-cold`, `scan-warm`, `viewer-open`, and `memory-peak` metrics
  in `Sources/photoship-bench/Metrics/BrowseMetrics.swift`, following [contracts/benchmark-cli.md](contracts/benchmark-cli.md#metrics-and-budgets).

**Checkpoint**: The US1 tests pass. Scenario A in quickstart passes. `photoship-bench --only
scan-cold,scan-warm,viewer-open,memory-peak` is within budget. This is the MVP: a fast offline
photo viewer.

---

## Phase 4: User Story 2 - Preview styles on a photo (Priority: P2)

**Goal**: A style panel in the viewer lists the built-in styles with mini-previews. Choosing one
shows it immediately. Hold to compare, undo or redo, and the choice is remembered per photo
across launches. Covers FR-011 to FR-015 and FR-017.

**Independent Test**: Open one photo, try every style, hold `\` to compare, use ⌘Z through the
choices, move away and back, and relaunch: the style is still there. The source file is
byte-identical. This is Scenario B in quickstart, plus `swift test --filter Styles`.

### Tests for User Story 2

- [X] T041 [P] [US2] Write `Tests/PhotoshipCoreTests/Styles/StyleCatalogTests.swift`:
  - every bundled style file decodes and passes validation from [contracts/style-definition.schema.json](contracts/style-definition.schema.json)
    and data-model.md `Style.id`, `Style.name`, `Style.description`, `Style.sortIndex`,
    `Style.kind`, `Style.adjustments`, and `Style.effects`;
  - exactly 8 styles load, with unique IDs and sort indexes, in FR-011 order;
  - no `Style.name` contains a term from a camera-manufacturer and film-simulation trademark
    denylist defined in the test (Constitution style-naming rule);
  - an invalid fixture style is excluded and an error is logged.
- [X] T042 [P] [US2] Write `Tests/PhotoshipCoreTests/Styles/StyleRendererTests.swift`,
  parameterized over every style and every `charts/` fixture:
  - output matches `Fixtures/references/<style>/<fixture>.png` within the R11 tolerance;
  - rendering twice gives identical bytes (FR-017);
  - data-model.md `StyleAssignment.strength` 0 is pixel-identical to the input (FR-016);
  - grain and vignette are resolution-independent: a 2048 px render downscaled to 1024 matches
    the 1024 px render within tolerance.
- [X] T043 [P] [US2] Write `Tests/PhotoshipCoreTests/Persistence/StyleAssignmentStoreTests.swift`:
  - applying replaces the existing assignment, and removing deletes it, keeping at most one
    data-model.md `StyleAssignment.photoID` per photo;
  - assignments round-trip across store reloads;
  - an unknown `StyleAssignment.styleID` is preserved on disk;
  - a rename carries the assignment by data-model.md `Photo.fileID`;
  - a deleted photo's assignment is removed after the next scan.

### Implementation for User Story 2

- [X] T044 [P] [US2] Implement `StyleDefinition` in `Sources/PhotoshipCore/Styles/StyleDefinition.swift`:
  - Codable structs mirroring [contracts/style-definition.schema.json](contracts/style-definition.schema.json):
    `StyleDefinition`, `ColorAdjustments`, `SplitTone`, `SpatialEffects`, `Grain`, and `Vignette`;
  - a `validate()` that enforces every constraint on data-model.md `Style.id`, `Style.name`,
    `Style.description`, `Style.sortIndex`, `Style.kind`, `Style.adjustments` (including 5
    tone-curve points with strictly increasing x), and `Style.effects`.
- [X] T045 [P] [US2] Create the 8 style files in `Sources/PhotoshipCore/Resources/styles/`:
  `vivid.json`, `nostalgic.json`, `natural.json`, `soft-portrait.json`, `cool-matte.json`,
  `golden-hour.json`, `monochrome.json`, and `sepia.json`. Use the starting values from research
  R15 and the descriptions from spec FR-011, with data-model.md `Style.sortIndex` 1 to 8 in
  FR-011 order and a fixed grain `seed` wherever grain is used.
- [X] T046 [US2] Implement `LUTBuilder` in `Sources/PhotoshipCore/Styles/LUTBuilder.swift`
  (depends on T011 and T044). It applies data-model.md `Style.adjustments` to a 64³
  identity-cube image in the fixed R6 order: white balance → exposure → contrast → tone curve →
  black lift → highlight roll-off → channel mix → saturation and vibrance → split toning.
  - The work happens in linear space.
  - For `Style.kind == .monochrome`, the first channel-mix row serves as luminance weights, and
    saturation and vibrance are ignored.
  - The output is the `Style.lut` float data for `CIColorCubeWithColorSpace`.
- [X] T047 [US2] Implement `StyleCatalog` in `Sources/PhotoshipCore/Styles/StyleCatalog.swift`
  (depends on T046). It:
  - loads every JSON file from `Bundle.module` `styles/`;
  - runs `validate()`, excluding invalid files and logging each one;
  - builds the LUTs concurrently at load;
  - exposes the styles ordered by data-model.md `Style.sortIndex`, with lookup by `Style.id`
    (`original` is reserved and is never a record).
- [X] T048 [US2] Implement `StyleRenderer` in `Sources/PhotoshipCore/Styles/StyleRenderer.swift`
  (depends on T047). It provides `render(_ image: CIImage, assignment: StyleAssignment?) -> CIImage`
  and is used unchanged for thumbnails, previews, and export (Constitution IV):
  - applies the LUT;
  - adds seeded grain scaled to the short edge, then a vignette with radius relative to the
    image (data-model.md `Style.effects`);
  - mixes in the original with `CIDissolveTransition` at strength / 100;
  - when data-model.md `StyleAssignment.strength` is 0, or there is no assignment, returns the
    input unchanged.
- [X] T049 [US2] Generate the reference images. Run
  `PHOTOSHIP_UPDATE_REFERENCES=1 swift test --filter StyleRendererTests` to write
  `Tests/PhotoshipCoreTests/Fixtures/references/<style>/<fixture>.png`. Review each by eye
  against its FR-011 look, tune the values in `Sources/PhotoshipCore/Resources/styles/*.json`,
  regenerate, then commit the references. Depends on T042 and T045 to T048.
- [X] T050 [US2] Add style assignments to `Sources/PhotoshipCore/Persistence/FolderStateStore.swift`
  and `Sources/PhotoshipCore/Persistence/StyleAssignment.swift`:
  - a `StyleAssignment` model with data-model.md `StyleAssignment.photoID`,
    `StyleAssignment.styleID`, `StyleAssignment.strength` (default 100), and
    `StyleAssignment.updatedAt`;
  - get, set, and remove operations;
  - a rename that rewrites `StyleAssignment.photoID` (matched by data-model.md `Photo.fileID`);
  - removal of assignments for deleted photos after a scan;
  - debounced saves.
- [X] T051 [US2] Add style operations to `AppModel` in `Sources/Photoship/AppModel.swift`:
  - `applyStyle(_:to:)` and `removeStyle(from:)` take a set of `PhotoID`s;
  - each call registers exactly one `UndoManager` action that restores the previous data-model.md
    `StyleAssignment` values exactly, with redo supported (FR-015);
  - a "target" resolves to the viewed photo in the viewer, or to the selection in the grid.
- [X] T052 [US2] Add the styled-thumbnail transform to `Sources/PhotoshipCore/Imaging/ThumbnailService.swift`.
  The T030 hook renders through `StyleRenderer`, with cache keys extended by style ID and strength.
  Use it for the style panel's mini-previews, rendered from the grid thumbnail.
- [X] T053 [P] [US2] Create the style panel in `Sources/Photoship/Styles/StylePanelView.swift`,
  following [contracts/ui-commands.md](contracts/ui-commands.md#style-panel):
  - Original first, then each style by data-model.md `Style.sortIndex`, each row showing
    `Style.name`, `Style.description`, and a mini-preview;
  - a checkmark on the active style;
  - a "Hold to compare" button.
- [X] T054 [US2] Integrate styles into the viewer in `Sources/Photoship/Viewer/PhotoViewerView.swift`
  and `Sources/Photoship/Viewer/ZoomableImageView.swift`:
  - render the screen-sized preview through `StyleRenderer`, wrapped in a `StylePreview`
    signpost;
  - cancel a stale render when the style changes;
  - holding `\` or the compare button shows the original;
  - re-render through the same pipeline at 1:1 zoom;
  - show the style panel with ⌥⌘S.
- [X] T055 [US2] Add the Style menu to `Sources/Photoship/Commands/AppCommands.swift`, following
  [contracts/ui-commands.md](contracts/ui-commands.md#menu-commands): Original (⌘⌫), one item per
  style (⌃1 to ⌃8, in data-model.md `Style.sortIndex` order), Show Style Panel (⌥⌘S), and Edit
  Undo/Redo wired to the window's `UndoManager`.
- [X] T056 [P] [US2] Add the `style-switch` metric in `Sources/photoship-bench/Metrics/StyleMetrics.swift`:
  a 3024×1964 preview rendered with every style, reporting the worst case against the 150 ms budget.

**Checkpoint**: The US2 tests pass. Scenario B in quickstart passes. `style-switch` is within
budget. US1 still passes.

---

## Phase 5: User Story 3 - Apply a style to selected photos and export them (Priority: P3)

**Goal**: Multi-select in the grid, apply or remove a style for all selected photos, see styled
thumbnails with chips, and export styled JPEG copies without ever overwriting a file or leaving
partial files. Covers FR-018 to FR-028.

**Independent Test**: Select 20 photos, apply Nostalgic, and export to an empty folder: 20 files
named `<name>-nostalgic.jpg`, with metadata kept. Exporting again produces `-2` files. Cancelling
leaves no temp files. Removing location strips GPS. The source folder checksums are unchanged.
This is Scenario C in quickstart, plus `swift test --filter Export` and `--filter Safety`.

### Tests for User Story 3

- [X] T057 [P] [US3] Write `Tests/PhotoshipCoreTests/Export/ExportNamingTests.swift`:
  - every row of the [contracts/export-output.md](contracts/export-output.md#file-name) table;
  - a base name containing dots, such as `trip.2024.jpg`;
  - case-insensitive collisions;
  - the `-9999` limit failing with `destinationUnwritable`;
  - the commit never overwrites: a pre-existing target keeps its original bytes, and the next
    suffix is used.
- [X] T058 [P] [US3] Write `Tests/PhotoshipCoreTests/Export/ExportServiceTests.swift`:
  - data-model.md `ExportJob.state` transitions (ready → running → completed, cancelling →
    cancelled, and failed);
  - after a cancel, finished files are kept and no `.photoship-*.tmp` remains;
  - an unwritable destination becomes `failed` with a reason;
  - selected photos with no style, and unreadable sources, become data-model.md
    `ExportItem.state` `skipped(.noStyle)` and `skipped(.unreadableSource)`;
  - leftover temp files older than 1 h are cleaned at start;
  - changing an assignment mid-export doesn't affect data-model.md `ExportItem.assignment`.
- [X] T059 [P] [US3] Write `Tests/PhotoshipCoreTests/Export/ExportMetadataTests.swift`, following
  [contracts/export-output.md](contracts/export-output.md#metadata):
  - EXIF, TIFF, and IPTC are copied, and `Software` is set;
  - the orientation-6 source exports upright with Orientation 1;
  - GPS is removed only when data-model.md `ExportSettings.removeLocation` is true;
  - the output carries an sRGB profile at full source dimensions;
  - data-model.md `ExportSettings.jpegQuality` changes file size in the expected direction.
- [X] T060 [P] [US3] Write `Tests/PhotoshipCoreTests/Styles/PreviewExportParityTests.swift`
  (SC-008): for every style, render a fixture through the preview path and through the full export
  path, read the exported JPEG back, downscale it to preview size, and compare within the R11
  tolerance.
- [X] T061 [P] [US3] Write `Tests/PhotoshipCoreTests/Safety/OriginalsUntouchedTests.swift`
  (FR-028, SC-007). It:
  - copies `folder-sample/` to a temporary folder and records SHA-256 checksums;
  - runs scan → metadata → thumbnails → assign styles → export, once to a separate destination
    and once with the source folder as the destination;
  - asserts that every original is byte-identical and that the only new files are export files
    matching the naming contract.

### Implementation for User Story 3

- [X] T062 [P] [US3] Implement `ExportSettings` in `Sources/PhotoshipCore/Export/ExportSettings.swift`:
  data-model.md `ExportSettings.destination` (a bookmark), `ExportSettings.jpegQuality` (clamped
  to its range, default 90), and `ExportSettings.removeLocation` (default false). It is
  persisted as data-model.md `AppSettings.exportDefaults` in `Sources/PhotoshipCore/Persistence/AppSettings.swift`.
- [X] T063 [P] [US3] Implement `ExportNaming` in `Sources/PhotoshipCore/Export/ExportNaming.swift`,
  following [contracts/export-output.md](contracts/export-output.md#file-name):
  - base name, style ID, and suffix generation, with case-insensitive collision checks;
  - `commit(tempURL:candidate:)` loops `renamex_np(..., RENAME_EXCL)`, retrying with the next
    suffix on `EEXIST`, up to 9999.
- [X] T064 [P] [US3] Implement `ExportMetadata` in `Sources/PhotoshipCore/Export/ExportMetadata.swift`.
  It builds the `CGImageDestination` properties from the source properties, following
  [contracts/export-output.md](contracts/export-output.md#metadata): copy EXIF, TIFF, IPTC, and
  GPS; drop GPS when data-model.md `ExportSettings.removeLocation` is true; set Orientation 1 and
  `Software`; drop maker notes; and set the new pixel dimensions.
- [X] T065 [US3] Implement `ExportService` in `Sources/PhotoshipCore/Export/ExportService.swift`
  (depends on T048, T063, and T064).
  - **Models**: `ExportJob`, with data-model.md `ExportJob.settings` snapshot, `ExportJob.items`,
    `ExportJob.state`, `ExportJob.completedCount`, and `ExportJob.totalCount`; and `ExportItem`,
    with an `ExportItem.assignment` snapshot and `ExportItem.state` with reasons.
  - **Concurrency**: a task group of up to `activeProcessorCount` items, at most 4 full-resolution
    images in flight, at utility priority.
  - **Per item**: full-res decode → `StyleRenderer` → sRGB → JPEG at data-model.md
    `ExportSettings.jpegQuality` → `.photoship-<UUID>.tmp` → `ExportNaming.commit`.
  - **Lifecycle**: clean leftover temp files at start, delete temp files on cancel or failure, and
    publish progress through an `AsyncStream`.
- [X] T066 [US3] Enable multi-selection in `Sources/Photoship/Grid/PhotoGridView.swift`, following
  [contracts/ui-commands.md](contracts/ui-commands.md#mouse-selection-in-the-grid-fr-018):
  - `allowsMultipleSelection`, with click, ⇧-click range, ⌘-click toggle, rubber-band selection,
    and ⇧+arrow extension;
  - selection state synced to `AppModel`;
  - an "*N* selected" toolbar label.
- [X] T067 [US3] Add batch styling to the grid in `Sources/Photoship/AppModel.swift` and
  `Sources/Photoship/Styles/StylePanelView.swift`:
  - `applyStyle` and `removeStyle` act on the whole selection as one undo action (FR-019);
  - the panel shows "Multiple" for a mixed selection;
  - ⌥⌘S opens the panel from the grid when there is a selection.
- [X] T068 [US3] Show styles on grid tiles in `Sources/Photoship/Grid/PhotoGridItem.swift`. Tiles
  render through the styled `ThumbnailService` transform and show:
  - a style-name chip for photos with a data-model.md `StyleAssignment` (FR-020);
  - a ⚠︎ chip when `StyleAssignment.styleID` is not in the catalog.
- [X] T069 [US3] Create the export sheet in `Sources/Photoship/Export/ExportSheet.swift`, following
  [contracts/ui-commands.md](contracts/ui-commands.md#export-sheet-fr-021-to-fr-024):
  - a destination chooser that remembers the last folder through its bookmark;
  - a quality slider over the data-model.md `ExportSettings.jpegQuality` range;
  - a "Remove location (GPS)" checkbox;
  - an "Export *N* photos" line plus a skipped-count line;
  - a progress view with *k* of *N* and Cancel, while browsing stays usable.

  Wire File ▸ Export Selected… (⌘E) in `Sources/Photoship/Commands/AppCommands.swift`, and add
  Edit ▸ Select All (⌘A) and Deselect All (⇧⌘A) there.
- [X] T070 [P] [US3] Create the export summary in `Sources/Photoship/Export/ExportSummaryView.swift`.
  It shows the exported, skipped, and failed counts, with a reason per item from data-model.md
  `ExportItem.state`, and a "Show in Finder" button for the destination (FR-026).
- [X] T071 [P] [US3] Add the `export-single` and `export-100` metrics in
  `Sources/photoship-bench/Metrics/ExportMetrics.swift`. Both write to a temporary directory that
  is removed afterwards.

**Checkpoint**: The US3 tests (Export, Safety, and parity) pass. Scenario C in quickstart passes.
The export metrics are within budget. US1 and US2 still pass.

---

## Phase 6: User Story 4 - Adjust a style's strength (Priority: P4)

**Goal**: A 0 to 100 strength control per style, with a live preview and one undo step per drag.
It applies to the viewed photo or to every selected photo and is used in export. Covers FR-016.

**Independent Test**: Apply Vivid, drag strength from 0 to 100 (0 looks like the original), set
40, export, and the export matches the preview. This is Scenario D in quickstart.

### Tests for User Story 4

- [X] T072 [P] [US4] Write `Tests/PhotoshipCoreTests/Styles/StrengthTests.swift`:
  - data-model.md `StyleAssignment.strength` 50 renders as the midpoint of the strength 0 and
    strength 100 renders, within tolerance;
  - the result changes monotonically from 0 to 100 on the gray ramp;
  - an export with strength 40 matches a strength-40 preview through the T060 parity path.

### Implementation for User Story 4

- [X] T073 [US4] Add the strength slider to `Sources/Photoship/Styles/StylePanelView.swift`:
  - 0 to 100 in steps of 1 (data-model.md `StyleAssignment.strength`), shown only when a style is
    active;
  - the preview updates while dragging;
  - one undo group per drag, from begin to end;
  - the change applies to every photo in the target (US4 scenario 4).
- [X] T074 [US4] Coalesce preview renders in `Sources/Photoship/Viewer/PhotoViewerView.swift`.
  Slider-driven renders collapse to the latest value, any in-flight render for an outdated value
  is cancelled, and the result is shown within the `StylePreview` signpost.
- [X] T075 [US4] Add Style ▸ Stronger (⌘]) and Weaker (⌘[) to `Sources/Photoship/Commands/AppCommands.swift`.
  They change strength by ±10, clamped to data-model.md `StyleAssignment.strength` range, and each
  is one undo action.
- [X] T076 [P] [US4] Add the `strength-drag` metric in `Sources/photoship-bench/Metrics/StrengthMetrics.swift`:
  re-render a 3024×1964 preview at 10 strengths, with a per-frame median budget of 33 ms.

**Checkpoint**: All four stories work. `swift test` passes in full. Scenario D in quickstart passes.

---

## Phase 7: Polish & Cross-Cutting Concerns

**Purpose**: Diagnostics, cache hygiene, docs, and full validation against the constitution.

- [X] T077 [P] Create `Sources/Photoship/Diagnostics/FPSOverlay.swift`, a debug-only FPS overlay
  driven by `CVDisplayLink` or `CADisplayLink`, toggled from a Debug menu that exists only in debug
  builds and is added in `Sources/Photoship/Commands/AppCommands.swift`.
- [X] T078 [P] Call `ThumbnailDiskCache.enforceLimit()` at launch and after each folder scan, in
  `Sources/Photoship/AppModel.swift`.
- [X] T079 [P] Add VoiceOver labels to grid tiles (file name and style), style rows (name and
  description), the strength slider, and the compare button, across
  `Sources/Photoship/Grid/PhotoGridItem.swift` and `Sources/Photoship/Styles/StylePanelView.swift`.
- [X] T080 [P] Update `README.md` with what Photoship is, the requirements, and the build, test,
  bundle, and benchmark commands. Link to `specs/001-photo-style-viewer/quickstart.md` instead of
  copying it.
- [X] T081 Run `swift run -c release photoship-bench --generate` (`Sources/photoship-bench/`) on the
  reference machine. Fix any metric that fails, or record a justification in the
  `specs/001-photo-style-viewer/plan.md` Complexity Tracking table
  (Constitution III). Note the final numbers in the commit message.
- [ ] T082 Run every manual scenario (A to E), the originals checksum check, and the UI performance
  checks in `specs/001-photo-style-viewer/quickstart.md`, using `scripts/bundle-app.sh` and
  `build/Photoship.app`. Fix any failure before marking the feature done.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: no dependencies.
- **Foundational (Phase 2)**: depends on Setup and blocks all user stories.
- **US1 (Phase 3)**: depends on Foundational. This is the MVP.
- **US2 (Phase 4)**: depends on Foundational, and on US1's viewer (T038) and `FolderStateStore`
  (T031) for the UI and persistence. The core style tasks (T041 to T049) depend only on
  Foundational and can start in parallel with US1.
- **US3 (Phase 5)**: depends on US1 (grid, T037) and US2 (`StyleRenderer` T048, assignments
  T050, style operations T051). The core export tasks (T057 to T059 and T062 to T064) need only
  Foundational and can start early.
- **US4 (Phase 6)**: depends on US2 (panel T053, renderer T048). The batch strength part depends
  on US3 multi-selection (T066).
- **Polish (Phase 7)**: depends on all stories.

### User Story Dependency Graph

```text
Setup ─► Foundational ─► US1 (MVP) ─► US2 ─► US3 ─► US4 ─► Polish
                    │                  ▲      ▲
                    ├─ core styles ────┘      │   (T041–T049: no UI, parallel with US1)
                    └─ core export ───────────┘   (T057–T059, T062–T064: parallel with US1/US2)
```

### Within Each User Story

- Models and value types first, then services, then UI, then commands, then benchmark metrics.
- `Sources/Photoship/AppModel.swift` and `Sources/Photoship/Commands/AppCommands.swift` are
  shared files, so tasks that touch them run sequentially in ID order.
- A story's tests must pass at its checkpoint.

### Parallel Opportunities

- **Setup**: T003, T004, T005, and T007 together after T001 and T002.
- **Foundational**: T008 to T016 are all [P]. T017 and T018 follow.
- **US1**: tests T019 to T025 together. Core services T026 to T029 and T032 together.
- **US2**: tests T041 to T043, plus T044 and T045 together. T053 and T056 alongside the
  integration work.
- **US3**: tests T057 to T061, plus T062 to T064 together. T070 and T071 alongside the UI work.
- **Cross-story**: the core style work (T041 to T049) and the core export work (T057 to T059 and
  T062 to T064) can proceed while US1's UI is being built.

---

## Parallel Example: User Story 1

```bash
# Tests together:
Task: "FolderScannerTests in Tests/PhotoshipCoreTests/Library/FolderScannerTests.swift"
Task: "PhotoMetadataReaderTests in Tests/PhotoshipCoreTests/Library/PhotoMetadataReaderTests.swift"
Task: "PhotoSorterTests in Tests/PhotoshipCoreTests/Library/PhotoSorterTests.swift"
Task: "ThumbnailDiskCacheTests in Tests/PhotoshipCoreTests/Imaging/ThumbnailDiskCacheTests.swift"

# Core services together:
Task: "FolderScanner in Sources/PhotoshipCore/Library/FolderScanner.swift"
Task: "PhotoMetadataReader in Sources/PhotoshipCore/Library/PhotoMetadataReader.swift"
Task: "PhotoSorter in Sources/PhotoshipCore/Library/PhotoSorter.swift"
Task: "ThumbnailDiskCache in Sources/PhotoshipCore/Imaging/ThumbnailDiskCache.swift"
```

## Parallel Example: User Story 2

```bash
Task: "StyleDefinition in Sources/PhotoshipCore/Styles/StyleDefinition.swift"
Task: "8 style JSON files in Sources/PhotoshipCore/Resources/styles/"
Task: "StyleCatalogTests in Tests/PhotoshipCoreTests/Styles/StyleCatalogTests.swift"
Task: "StyleAssignmentStoreTests in Tests/PhotoshipCoreTests/Persistence/StyleAssignmentStoreTests.swift"
```

## Parallel Example: User Story 3

```bash
Task: "ExportNaming in Sources/PhotoshipCore/Export/ExportNaming.swift"
Task: "ExportMetadata in Sources/PhotoshipCore/Export/ExportMetadata.swift"
Task: "ExportSettings in Sources/PhotoshipCore/Export/ExportSettings.swift"
Task: "ExportNamingTests in Tests/PhotoshipCoreTests/Export/ExportNamingTests.swift"
Task: "OriginalsUntouchedTests in Tests/PhotoshipCoreTests/Safety/OriginalsUntouchedTests.swift"
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Phase 1 Setup → Phase 2 Foundational.
2. Phase 3 (US1).
3. **Stop and validate**: run the US1 tests, quickstart Scenario A, and the browse benchmark
   metrics. The result is a usable, fast, offline photo viewer.

### Incremental Delivery

1. US1 → a viewer you can use daily.
2. US2 → try styles on any photo (the core creative value).
3. US3 → batch-style and export real files (the tool is complete).
4. US4 → fine-tune strength.

Each step ends at a checkpoint where all earlier stories still pass. Commit directly to `main`
after each green checkpoint, or after a logical group of tasks, following the constitution's
Development Workflow.

### Solo Sequencing Tip

While waiting on manual UI checks in a story, pick up the [P] core tasks of the next story
(styles during US1, export during US2). They have no UI dependencies.

---

## Notes

- [P] tasks touch different files and have no dependencies on incomplete tasks.
- The [Story] label maps each task to its user story for traceability.
- Field constraints are defined once in [data-model.md](data-model.md). Tasks cite `Entity.field`
  rather than restating them.
- Benchmark metrics (T040, T056, T071, T076) must be within budget at each checkpoint
  (Constitution III).
