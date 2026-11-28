# Quickstart: Validate the Timeline Gallery

The build and run setup is the same as feature 001 ([001 quickstart](../001-photo-style-viewer/quickstart.md)).

## Automated checks

| Command | Proves | Covers |
|---|---|---|
| `swift test --filter TimelineGroupingTests` | Day and month sections by local capture day (including EXIF offsets); newest-first section and photo order; the File Name sort gives one section; undated and unreadable photos are grouped by modification day | FR-001 to FR-003, FR-007 |
| `swift test --filter TimelineLayoutTests` | Every rule in [contracts/timeline-layout.md](contracts/timeline-layout.md): exact width fill, last row, clamps, tall-row guard, headers, determinism, anchors round-trip, minimum density | FR-004, FR-005, FR-010, SC-005 |
| `swift test --filter "PhotoMetadataReaderTests\|JPEGHeaderReaderTests"` | `captureUTCOffset` is read from EXIF, and the fast reader matches ImageIO | research R3 |
| `swift test --filter FolderStateStoreTests` | `zoomLevel` round-trip and migration from `thumbnailSize`; descending default for new folders; saved sort kept; offset persisted | FR-011, research R7 |
| `swift test` | Every 001 and 002 test still passes | FR-018, SC-008 |
| `swift run -c release photoship-bench --only timeline-layout,scan-cold,scan-warm` | Layout of 10,000 photos ≤ 16 ms; first-screen budgets unchanged | SC-001, SC-003 |

## Manual scenarios

Run with `scripts/bundle-app.sh` and `open build/Photoship.app`. For a large folder, use
`swift run -c release photoship-bench --generate --count 10000` and open the generated folder.

### A. Timeline (US1)

1. Open a folder with photos from several days and of mixed shapes. You see day headings, newest
   first. Portraits are tall and panoramas are wide (up to 4:1), and nothing else is cropped.
2. Resize the window. Rows re-flow to the edges, and the top photo stays in view.
3. Scroll through a long day. Its heading stays pinned until the next heading pushes it up.
4. Open a photo, then press → several times. The order is newest first. Press Esc and you're
   back at that photo in the timeline.

### B. Zoom and scrubber (US2)

1. Pinch out over a specific photo. The levels step Medium → Small → Month, and that photo stays
   under the pointer. ⌘= and ⌘− step back, and ⌘1 to ⌘6 jump to a level.
2. At Month, headings read "June 2024".
3. Hover the scrubber. A month and year bubble follows the pointer. Drag it to two years ago, and
   that month's photos are on screen within about 0.3 s.
4. Relaunch. The folder reopens at the same zoom level.

### C. Selection (US3)

1. Hover a photo, then click its circle. It's selected, the viewer doesn't open, and the
   selection bar shows "1 selected".
2. Click two more photos. They toggle. ⇧-click a photo in another day, and the whole range
   between them is selected.
3. Hover a day heading and click its circle. The whole day is selected. Click it again and the
   day is deselected.
4. Click **Styles** in the selection bar and apply a style. Every selected photo gets it. Click
   **Export…** and the export sheet opens for the selection (001).
5. Press Esc. The selection clears, and clicking a photo opens the viewer again.

## UI performance checks

| Check | How | Pass |
|---|---|---|
| Scrolling | Debug ▸ Show FPS Overlay; fling through the 10,000-photo timeline at Medium and at Month | ≥ 58 fps; no blank tile shown for more than 0.2 s |
| Re-flow | Resize the window quickly, and pinch through all levels | Smooth, with the view settling within 0.2 s |
| First screen | `FolderOpen` signpost, compared with before this feature | Within the 001 budgets |

## Done when

- [ ] `swift test` passes.
- [ ] `photoship-bench` exits 0.
- [ ] Manual scenarios A to C pass, along with the UI performance checks.
