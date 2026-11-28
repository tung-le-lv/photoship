# Quickstart: Build, Run, and Validate Photo Style Viewer

How to prove the feature works end to end. Implementation details belong in `tasks.md`. This guide
covers only how to build, run, and check the results.

## Prerequisites

- An Apple Silicon Mac on macOS 14 or later. Budgets are defined on an 8 GB machine
  (Constitution III).
- A Swift 6 toolchain. The Command Line Tools are enough (`xcode-select --install`). Check with
  `swift --version`, which should report Swift 6.x. Xcode is optional.
- About 9 GB of free disk space if you generate the benchmark folder.
- A folder of your own photos for manual checks, ideally mixed JPEG and HEIC from different
  cameras, with some portrait-orientation shots.

## Build and run

```sh
swift build                          # debug build of every target
swift test                           # all automated tests (Constitution V)
scripts/bundle-app.sh                # release build → build/Photoship.app (sandboxed, ad-hoc signed)
open build/Photoship.app
```

During development, `swift run Photoship` launches the app unbundled and without the sandbox.
Use the bundled app for any check that involves recent folders or the sandbox.

## Automated checks

| Command | Proves | Covers |
|---|---|---|
| `swift test --filter Styles` | Every style file validates against [style-definition.schema.json](contracts/style-definition.schema.json); every style matches its reference images; strength 0 equals the original; preview/export parity | FR-011, FR-012, FR-016, FR-017, SC-008 |
| `swift test --filter Library` | Supported formats only, no subfolders, sort order and tie-breaks, rename carries the assignment | FR-001 to FR-003, FR-010 |
| `swift test --filter Export` | Naming and collision rules, `RENAME_EXCL` commit, no temp files after cancel or failure, metadata copy, GPS removal, sRGB profile | FR-021 to FR-027, [export-output.md](contracts/export-output.md) |
| `swift test --filter Safety` | A full scan → style → export run leaves every source file byte-identical | FR-028, SC-007 |
| `swift run -c release photoship-bench --generate` | All performance budgets; exits 1 on a >10% miss | SC-001 to SC-005, [benchmark-cli.md](contracts/benchmark-cli.md) |

To update style reference images after an intended look change, run
`PHOTOSHIP_UPDATE_REFERENCES=1 swift test --filter Styles`, then review the changed PNGs by eye
before committing.

## Manual validation scenarios

Run these with `build/Photoship.app`. Before you start, record checksums of your test folder:

```sh
find ~/Pictures/test-folder -type f -exec shasum {} + | sort > /tmp/before.txt
```

### Scenario A: Browse (US1)

1. Launch the app. The empty state offers Open Folder (⌘O).
2. Open the test folder. Thumbnails appear within about 1 second, sorted oldest first, and
   non-photo files are absent.
3. Press ⌘1, ⌘2, and ⌘3. The tile size changes.
4. Use View ▸ Sort By ▸ File Name. The order changes immediately.
5. Double-click a portrait photo. It opens the right way up, with its name, date, dimensions, and
   camera shown.
6. Press → and ← to step through photos, then Esc. You're back in the grid with that photo
   highlighted.
7. Quit and relaunch. The same folder opens, and File ▸ Open Recent lists it.
8. In Finder, copy a new photo into the folder and rename another. The grid updates within
   5 seconds (SC-010).

### Scenario B: Preview styles (US2)

1. Open a photo, then press ⌥⌘S. The style panel lists Original plus 8 styles, each with a
   mini-preview.
2. Click through every style. Each one appears with no noticeable delay.
3. Hold `\`. The original shows while held, and the style returns on release.
4. Press ⌘Z several times. Previous choices come back in reverse order.
5. Move to another photo and back. The chosen style is still applied.

### Scenario C: Batch style and export (US3)

1. In the grid, click one photo, ⇧-click a photo 19 later, then ⌘-click to toggle one off and
   back on. The toolbar shows "20 selected".
2. Press ⌃2 (Nostalgic). All 20 thumbnails change and show a "Nostalgic" chip.
3. Press ⌘E, choose an empty destination, and export. Progress shows *k* of 20, and you can keep
   browsing while it runs.
4. The destination holds 20 files named `<name>-nostalgic.jpg`. Check one with
   `mdls -name kMDItemContentCreationDate -name kMDItemAcquisitionModel <file>` to confirm the
   date and camera were kept.
5. Export the same 20 again into the same destination. You get `-2` files and nothing is
   overwritten.
6. Start an export of 20 or more and cancel it partway. Finished files remain, and
   `ls -a <dest> | grep photoship` shows no temp files.
7. Export with "Remove location" checked. `mdls -name kMDItemLatitude <file>` returns `(null)`.
8. Quit, relaunch, and reopen the folder. The style chips are still there.

### Scenario D: Strength (US4)

1. Apply Vivid to a photo and drag the strength slider. The preview follows smoothly.
2. Set strength to 0 and hold `\`. There is no visible change.
3. Set 40, export, and compare with the preview. They match.

### Scenario E: Edge cases

- **Empty folder**: open an empty folder. You see an empty state listing the supported types.
- **Corrupt file**: add a file renamed to `broken.jpg` that contains text. It shows a "Can't
  open" tile, doesn't block anything else, and is listed as skipped in an export summary.
- **Missing folder**: open a folder on a USB drive and unplug it. A banner explains the folder is
  unavailable. Plug it back in and the grid recovers, with styles kept.
- **Offline (SC-009)**: turn Wi-Fi off and repeat Scenarios A to D. Everything works.

### Finish: Originals untouched (SC-007)

```sh
find ~/Pictures/test-folder -type f -exec shasum {} + | sort > /tmp/after.txt
diff /tmp/before.txt /tmp/after.txt && echo "originals unchanged"
```

If the destination was inside the test folder, the only differences allowed are the new export
files.

## UI performance checks (Constitution III)

The benchmark covers core timings. Check these by hand with the bundled app on the reference
machine:

| Check | How | Pass |
|---|---|---|
| First grid screen | Instruments ▸ os_signpost, interval `FolderOpen` (folder chosen → first tiles drawn) | ≤ 1 s cold, ≤ 300 ms warm |
| Grid scrolling | Debug ▸ Show FPS Overlay (debug builds), then fling-scroll the 1,000-photo folder | ≥ 58 fps sustained; no blank tile for more than 200 ms |
| Main thread stalls | Instruments ▸ Hangs while doing Scenarios A to C | No hang over 50 ms |
| Style switch | Signpost interval `StylePreview` | ≤ 150 ms |

## Done when

- [ ] `swift build` and `swift test` pass.
- [ ] `photoship-bench` exits 0 on the reference machine.
- [ ] Manual Scenarios A to E pass, the originals check reports no changes, and the UI
      performance checks pass.
