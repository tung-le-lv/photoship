# Phase 0 Research: Photo Style Viewer

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md) | **Date**: 2026-11-28

Each section records a decision, why it was chosen, and what else was considered. Every item
marked NEEDS CLARIFICATION in the plan's first draft of Technical Context is resolved here.

Environment facts these decisions rely on (checked on the developer machine, 2026-11-28):
macOS 27.0 on Apple Silicon, Swift 6.4 from the Command Line Tools, **no Xcode installed**.
A probe package confirmed that `swift build` builds a SwiftUI executable linking Core Image and
ImageIO, and that `swift test` runs swift-testing tests, using only the Command Line Tools.

---

## R1. Application platform and UI framework

**Decision**: Native macOS app in **Swift 6** (language mode 6, strict concurrency), with a
**SwiftUI** app shell and **AppKit** where SwiftUI is too slow or too limited (the thumbnail grid,
see R7). Minimum OS: **macOS 14 Sonoma**.

**Rationale**:
- ImageIO and Core Image ship with the OS. They give hardware-accelerated decoding for JPEG, HEIC,
  PNG, and TIFF, embedded-thumbnail extraction, EXIF/GPS read and write, and full color
  management. Together these cover FR-002, FR-008, FR-024, and FR-025 with no third-party code.
- A GPU (Metal) Core Image pipeline running on Apple Silicon is the most direct route to the
  150 ms style-switch and 2 s export budgets (Constitution III).
- Native multi-selection, menus, keyboard shortcuts, undo (`UndoManager`), and open panels match
  user expectations for FR-007, FR-015, and FR-018 without having to rebuild them.
- macOS 14 gives the `@Observable` macro and current SwiftUI APIs while still covering machines
  several years old.

**Alternatives considered**:
- **Tauri (Rust + system webview)**: cross-platform and light. But HEIC decoding needs libheif
  (LGPL, C dependency), color management needs LittleCMS, GPU processing needs wgpu shaders
  written by hand, and every pixel crosses a webview boundary. Much more work to reach the same
  budgets on the primary platform.
- **Electron**: heavy memory footprint. Image processing would happen in JavaScript, WebGL, or
  native add-ons, and HEIC support is poor. Conflicts with the Constitution III memory rules.
- **Flutter / Qt**: cross-platform UI, but image I/O and color management still need native
  plugins per OS. No gain on macOS.
- **Cross-platform cost**: choosing Apple frameworks rules out Windows and Linux for this
  feature. This is recorded and justified in the plan's Complexity Tracking table, as the
  constitution's Platform & Product Constraints require.

## R2. Build system and toolchain

**Decision**: **Swift Package Manager only.** There is no checked-in Xcode project. A
`scripts/bundle-app.sh` script wraps the release executable in a `Photoship.app` bundle, adding
`Info.plist`, entitlements, and an ad-hoc code signature.

**Rationale**: The machine has only the Command Line Tools, and the probe proved SwiftPM can build
and test everything. SwiftPM keeps the project text-only and diffable. Xcode can still open
`Package.swift` directly if it is installed later.

**Alternatives considered**: An Xcode project (`.xcodeproj`) needs Xcode, which isn't installed,
and produces noisy diffs. Tuist or XcodeGen add a tool for no benefit at this size.

## R3. Testing framework

**Decision**: **swift-testing** (`import Testing`) for all automated tests, run with `swift test`.

**Rationale**: It ships with the Swift 6 toolchain and was proven to work with the Command Line
Tools alone. It supports parameterized tests, so one test can cover every built-in style
(Constitution V). XCTest is not guaranteed to be available without Xcode.

**Alternatives considered**: XCTest (availability without Xcode isn't guaranteed). Snapshot
testing libraries such as swift-snapshot-testing are an unnecessary dependency, because R11
defines a small reference-image comparison helper instead.

## R4. Decoding, downsampling, and thumbnails

**Decision**: Use **ImageIO** for all decoding:
- Grid thumbnails use `CGImageSourceCreateThumbnailAtIndex` with `ThumbnailMaxPixelSize` set to
  the largest grid tile size × backing scale (capped at 512 px). The flags are
  `CreateThumbnailFromImageIfAbsent` (prefers the embedded EXIF thumbnail when it is big enough),
  `CreateThumbnailWithTransform` (applies orientation), and `ShouldCacheImmediately`.
- Viewer previews use the same call with max pixel size = viewer size × backing scale. Full
  resolution is decoded only for 1:1 zoom and for export.
- Metadata (capture date, camera, dimensions, orientation, color profile) comes from
  `CGImageSourceCopyPropertiesAtIndex` with `ShouldCache = false`, which reads headers only.

*As implemented, after the first benchmark run on the reference machine* (scan-cold 1226 ms and
viewer-open 241 ms, both over budget):

- **JPEG headers use a dedicated reader.** ImageIO's property parsing cost about 1 ms per file
  and got slower beyond about 4 threads. A small JPEG header reader
  (`Library/JPEGHeaderReader.swift`) now reads dimensions, EXIF orientation, dates, model and
  ICC profile name from the first 192 KB of the file. It declines anything unexpected, and
  ImageIO handles those cases and all other formats. Tests check it field by field against
  ImageIO. ImageIO fallback concurrency is capped at 4.
- **Downsampling snaps to power-of-two reductions.** A request just above
  `longestEdge / 2^k` (within 5%) snaps down to it, so JPEG decodes at reduced scale. A 3024 px
  preview of a 6000 px photo becomes 3000 px: about 40 ms instead of about 200 ms.
- **Result:** scan-cold 564 ms and viewer-open 66 ms.

**Rationale**: For JPEG, ImageIO downsamples during decoding (DCT scaling), so the grid never
decodes 24 MP images (Constitution III). Embedded thumbnails make first-screen grid fills nearly
free. Orientation and color profiles are handled by the OS (FR-008).

**Alternatives considered**: Decode full and resize with Core Image or vImage (wastes memory and
time). `QLThumbnailGenerator` (asynchronous with less control over size and caching; slower for
batches).

## R5. Thumbnail and metadata caching

**Decision**:
- **Memory**: an `NSCache` of decoded thumbnails, with a cost limit equal to the bytes of
  ~3 screens of tiles at the current size. This keeps memory bounded on 10,000-photo folders.
- **Disk**: thumbnails saved as JPEG (quality 0.8) under
  `~/Library/Caches/<bundle-id>/thumbnails/`. Each file is keyed by a SHA-256 of
  `(absolute path, file size, modification date, max pixel size)`, so an edited or replaced
  source automatically misses the cache.
- **Metadata index**: a per-folder JSON index of photo metadata in Application Support (see
  [contracts/app-data.md](contracts/app-data.md)), so reopening a folder sorts by capture date
  without reading any photo headers.
- The disk cache is capped at 2 GB, evicting least recently used entries, with the cap checked
  at launch and after each folder scan.

**Rationale**: Meets "re-open a previously opened folder ≤ 300 ms" (Constitution III, SC-001).
Keeps all app data outside the user's photo folders (Constitution II, FR-030).

**Alternatives considered**: SQLite for the index (more machinery than one JSON file per folder
needs at this scale). Storing thumbnails in the photo folder (violates FR-030).

## R6. Style pipeline

**Decision**: A single **Core Image** pipeline driven by declarative JSON **style definitions**
([contracts/style-definition.schema.json](contracts/style-definition.schema.json)). It renders in
two stages:

1. **Color and tone stage, baked into a 3D LUT.** Each style's color and tone adjustments are
   applied in a fixed order: white balance → exposure → contrast → tone curve → black lift (fade)
   → highlight roll-off → channel mix → saturation and vibrance → split toning. They are compiled
   once, when the style loads, into a 64³ color cube, which is applied with
   `CIColorCubeWithColorSpace`.

   *As implemented:* the cube is computed directly in Swift (`ColorPipeline` in
   `Styles/LUTBuilder.swift`), not by running Core Image filters on an identity-cube image. Its
   domain is gamma-encoded Display P3: 64 samples are spaced more evenly to the eye in a
   gamma-encoded space than in a linear one, and P3 keeps wide-gamut sources from being clipped
   in the preview. White balance and exposure are computed in linear light inside the pipeline.
   The CPU math is deterministic and directly unit-testable.
2. **Spatial effects stage**, applied after the LUT: film grain from a seeded noise texture,
   scaled relative to the image's short edge so that grain looks the same in preview and export;
   then vignette, with radius relative to image size.

**Strength** (FR-016) is a linear mix between the original and the styled image
(`CIDissolveTransition` with time = strength / 100). At strength 0 the pipeline is skipped
entirely, so the result is exactly the original. One shared, Metal-backed `CIContext` with
caching enabled serves the preview, thumbnail, and export paths.

**Rationale**:
- Styles are data, preview and export use the same renderer, and adding a style needs no code
  change (Constitution IV, FR-011, FR-012).
- A LUT lookup is a single cheap GPU operation however many adjustments a style has, so a style
  switch on a screen-sized preview stays well under 150 ms (SC-004).
- Scaling spatial effects by relative size is what keeps the preview and export matching
  (SC-008). Pure per-pixel color work is identical at any resolution.
- Determinism (FR-017): same inputs, same LUT, same seeded noise, and the same context options
  give the same output on a given machine. Tests compare against reference images within a
  tolerance (R11), because GPU floating point can differ in the last bit between GPU families.

**Alternatives considered**:
- **Running the full filter chain per render**: works, but it costs more per render and gets
  slower as styles grow. The LUT bake moves that cost to load time.
- **Shipping hand-made `.cube` LUT files**: opaque and hard to tune or review. The schema allows
  adding an imported LUT later without changing this design.
- **Metal shaders written by hand**: more code to own. Core Image already fuses filters into GPU
  kernels.

## R7. Thumbnail grid implementation

**Decision**: **`NSCollectionView`** (AppKit), wrapped for SwiftUI with `NSViewRepresentable`.
It uses a flow layout, recycled items, asynchronous thumbnail loading per visible item, and a
prefetch window of about 2 screens.

**Rationale**: SC-002 requires 60 fps scrolling with 10,000 items, and FR-018 requires native
click, Shift-click, Command-click, and Select All behavior. `NSCollectionView` provides cell
recycling and standard multi-selection semantics. SwiftUI `LazyVGrid` doesn't recycle views and
has no native multi-selection on macOS 14.

**Alternatives considered**: SwiftUI `LazyVGrid` with custom selection handling (scroll
performance at 10,000 items is uncertain, and selection would have to be rebuilt by hand).

## R8. Viewer rendering and zoom

**Decision**: The viewer shows a screen-sized `CGImage` (from R4) passed through the style
renderer, displayed in an AppKit `NSImageView`-based view. Zooming to 1:1 loads the
full-resolution image in the background and renders it through the same pipeline, showing a
progress indicator while it loads. The style panel's mini-previews render from the grid
thumbnail.

**Rationale**: Keeps the viewer open time under 200 ms and the style switch under 150 ms
(Constitution III). Full-resolution work happens only on request. Tiled rendering is deferred:
very large photos (the 100 MP edge case) may be slower, but the UI stays responsive.

**Alternatives considered**: An `MTKView` drawing Core Image output directly (faster for
continuous slider drags, but more code). Revisit only if the strength-slider benchmark misses its
budget.

## R9. Folder access, sandboxing, and recent folders

**Decision**: Ship with **App Sandbox** enabled and these entitlements:
- `com.apple.security.files.user-selected.read-write`, because export needs write access to the
  chosen destination;
- `com.apple.security.files.bookmarks.app-scope`.

Folders are chosen in `NSOpenPanel`. Recent folders (FR-009) and the last export destination are
stored as **security-scoped bookmarks** so they reopen without asking again. Source photos are
only ever opened with read-only APIs (`CGImageSourceCreateWithURL`). No code path writes to,
renames, or deletes inside a source folder.

**Rationale**: The sandbox enforces the "no network, no stray writes" stance at the OS level.
Bookmarks are the sanctioned way to keep folder access across launches. Constitution I and II.

**Alternatives considered**: No sandbox (simpler during development, and allowed via a
`--no-sandbox` flag on the bundle script, but releases stay sandboxed). Requesting full disk
access (excessive).

## R10. Detecting folder changes

**Decision**: An **FSEvents** stream on the open folder (file-level events, 0.5 s latency). On
events, a debounced rescan diffs the folder against the current list and applies inserts,
removals, and renames to the grid. A rename is matched by the file's volume-unique file ID, so its
style assignment moves with it.

**Rationale**: Meets "appears within 5 seconds" (FR-010, SC-010) with a wide margin. FSEvents
handles volumes being removed (the "folder becomes unavailable" edge case) through its root-change
events.

**Alternatives considered**: A `DispatchSource` vnode watcher (only reports that something
changed, and misses some network volumes). Polling (wasteful).

## R11. Reference-image tests and tolerance

**Decision**: Every built-in style is tested by rendering small fixture images and comparing them
against stored reference PNGs. The fixtures are a 24-patch color chart, a gray ramp, a skin-tone
patch set, and two photos at 1024 px, all generated by script or CC0-licensed.
- **Tolerance**: per-channel absolute difference in 8-bit sRGB, mean ≤ 0.5 and max ≤ 3.
- **Regenerating references**: run tests with `PHOTOSHIP_UPDATE_REFERENCES=1` to rewrite the
  references, and review the diff by eye before committing.
- **Preview and export parity test** (SC-008): render one fixture through the preview path and the
  export path, downscale the export to the preview size, and compare.

*As implemented:* reference images are stored at 256 px on the long edge, about 550 KB for all
40, to keep the repository small. The parity and resolution-independence tests compare
against an unstyled baseline that goes through the same two paths. The style's own contribution
must stay within +0.5 mean of that baseline, because resampling order and JPEG encoding differ
between the paths even with no style.

**Rationale**: This is the testing Constitution V requires. The tolerance absorbs GPU rounding
differences while still catching any visible change to a look.

**Alternatives considered**: ΔE2000 comparison (more accurate, but more code for little gain at
this stage). Exact byte equality (fails across GPU families).

## R12. Export writing, naming, and atomicity

**Decision**:
- **Rendering**: full resolution through the shared pipeline, converted to sRGB, and written with
  `CGImageDestination` as JPEG at quality 0.90 by default (adjustable, FR-022). The sRGB profile
  is embedded (FR-025).
- **Metadata**: the source's EXIF, TIFF, IPTC, and GPS dictionaries are copied. Orientation is
  reset to 1 (up), because the pixels are already rotated. GPS is dropped when "Remove location"
  is on (FR-024).
- **Naming**: `<original base name>-<style id>.jpg`, then `-2`, `-3`, and so on if the name exists
  (FR-023). Full rules are in [contracts/export-output.md](contracts/export-output.md).
- **Atomicity**: write to `.photoship-<UUID>.tmp` in the destination folder, then rename with
  `renamex_np(..., RENAME_EXCL)`. That rename fails rather than overwrites, and on failure the next
  number is tried. Temporary files are deleted on cancel or error, and leftover `.photoship-*.tmp`
  files are cleaned from the destination when the next export starts (FR-027).
- **Concurrency**: exports run in a task group with a limit of
  `ProcessInfo.activeProcessorCount` items in parallel, plus a memory guard that allows at most
  4 full-resolution images in flight. Rendering runs at utility priority so browsing stays smooth
  (SC-005).

**Rationale**: No-overwrite is guaranteed by the file system call itself, not by a
check-then-write race (Constitution II).

**Alternatives considered**: `FileManager.moveItem` (also fails if the target exists, but its
error handling is less precise). Writing directly to the final name (could leave partial files).

## R13. Persisting style assignments and settings

**Decision**: **Codable JSON files** in `~/Library/Application Support/<bundle-id>/`:
- `settings.json`: app settings, recent folder bookmarks, and the last export destination.
- `folders/<folder-id>.json`: per folder, the metadata index (R5) and style assignments.
  `<folder-id>` is a SHA-256 of the folder's volume UUID and file ID, so it survives the folder
  being renamed or moved within its volume.

Writes are atomic (`Data.write(options: .atomic)`), debounced to at most once per second, and
flushed on quit. Each file carries a `schemaVersion` so it can be migrated later. Undo and redo
(FR-015) use `UndoManager` in memory and are not persisted.

**Rationale**: The data is small: thousands of assignments come to well under 1 MB. JSON needs no
dependencies, is easy to inspect, and avoids SwiftData or Core Data model tooling that assumes
Xcode.

**Alternatives considered**: SwiftData (its macros and model tooling are not reliably available
without Xcode). SQLite through GRDB (an unneeded dependency). `UserDefaults` for assignments
(wrong tool for per-folder data that can grow large).

## R14. Performance verification

**Decision**: A `photoship-bench` executable target measures the core-level budgets headlessly:
folder scan and first 40 thumbnails (cold and warm cache), viewer preview decode, style switch on
a 3024×1964 preview, single 24 MP export, and a 100-photo batch export. It prints a table and
JSON, and exits non-zero when a budget is missed by more than 10%.
- **Test folder**: `--generate` builds 1,000 synthetic 24 MP JPEGs (about 8 GB) in
  `~/Library/Caches/photoship-bench/`. Alternatively, `--folder` points at any real folder.
- **UI-level budgets** (grid scrolling fps and first screen visible) are checked with
  `os_signpost` intervals in the app, a debug FPS overlay, and Instruments, as listed in
  [quickstart.md](quickstart.md).

**Rationale**: Constitution III requires a runnable benchmark before changes to budgeted paths
land. Measuring headlessly makes it repeatable from the terminal.

**Alternatives considered**: XCTest performance metrics (tie the benchmark to the test runner,
and XCTest may not be available). Manual timing only (not repeatable).

## R15. Built-in style starting values

**Decision**: Ship the 9 styles from FR-011 as JSON files in `Sources/PhotoshipCore/Resources/styles/`. The
starting parameters below are tuned by eye against the reference fixtures during
implementation, and the references are then locked in by R11.

| Style | Key adjustments |
|---|---|
| Original | Identity; no file needed (handled in code as "no assignment") |
| Vivid | contrast +25, saturation +30, vibrance +20, slight S-curve, highlight roll-off 0.2 |
| Nostalgic | temperature +18, black lift 0.08, highlight roll-off 0.35, saturation −15, split tone (warm highlights, teal shadows), grain 0.25 |
| Natural | contrast −5, black lift 0.03, vibrance +8 |
| Soft Portrait | contrast −20, saturation −8, warm skin bias through the channel mix, highlight roll-off 0.3 |
| Cool Matte | temperature −15, black lift 0.12, saturation −25, contrast −10 |
| Golden Hour | temperature +30, tint +6, vibrance +15, warm highlights through split tone |
| Monochrome | monochrome channel weights (0.30, 0.59, 0.11), contrast +15, grain 0.2 |
| Sepia | monochrome weights, split tone (brown highlights and shadows), black lift 0.05 |

**Rationale**: Original names and original parameters, as the constitution's style-naming rule
requires.
