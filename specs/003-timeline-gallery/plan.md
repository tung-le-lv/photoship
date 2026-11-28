# Implementation Plan: Timeline Gallery

**Branch**: `003-timeline-gallery` | **Date**: 2026-11-28 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/003-timeline-gallery/spec.md`

## Summary

Turn the uniform thumbnail grid into a photo timeline with the behavior of popular photo-library
apps:
- **Dated sections:** photos grouped by local capture day (or month), newest first, under pinned
  headings.
- **Uncropped rows:** each photo at its real shape, in justified rows of equal height.
- **Zoom:** four levels, by pinch or keyboard, keeping your place.
- **Scrubber:** a year and month bar along the right edge for jumping through time.
- **Check-circle selection:** with whole-day selection and a selection bar.

The approach:
- **Testable core:** two pure, headless pieces in `PhotoshipCore`, `TimelineGrouping` (sections)
  and `TimelineLayout` (justified frames), both unit-tested.
- **Same grid machinery:** a custom collection-view layout renders those frames inside the
  existing `NSCollectionView`, so recycling, prefetch, the thumbnail pipeline, selection and the
  style and export flows from 001 and 002 all carry over.

Rationale is in [research.md](research.md).

## Technical Context

**Language/Version**: Swift 6.4, Swift 6 language mode (unchanged)

**Primary Dependencies**: Apple frameworks only: AppKit (`NSCollectionView` with a custom
`NSCollectionViewLayout`), SwiftUI, and Foundation's `Calendar`/`TimeZone`. Nothing new.

**Storage**: `folders/<id>.json` gains the optional keys `zoomLevel` and per-photo
`captureUTCOffset`. `schemaVersion` stays 1, and `thumbnailSize` is still written
([contracts/folder-state-additions.md](contracts/folder-state-additions.md)).

**Testing**: swift-testing:
- `TimelineGrouping`: day and month buckets, local-offset days, ordering, File Name mode;
- `TimelineLayout`: exact width fill, last row, clamping, determinism, anchors;
- capture offset parsing and persistence;
- zoom level persistence and migration.

Grid interaction (circles, pinch, scrubber) is checked manually through the quickstart.

**Target Platform**: macOS 14+ on Apple Silicon (unchanged)

**Project Type**: desktop-app (the existing SwiftPM package)

**Performance Goals**:

| Interaction | Budget | Source |
|---|---|---|
| First screen | ≤ 1 s cold, ≤ 300 ms warm | SC-001, unchanged benchmarks |
| Timeline scrolling at 10,000 photos | 60 fps | SC-002 |
| Re-flow on zoom or resize | ≤ 0.2 s | SC-003 |
| Layout of 10,000 photos (`timeline-layout`) | ≤ 16 ms | research R9 |
| Scrubber jump to visible thumbnails | ≤ 0.3 s | SC-004 |

**Constraints**:
- Layout and grouping run on the main thread inside layout passes, so they must stay well under
  the 50 ms limit.
- No crop beyond the panorama limits.
- All 001 and 002 grid behaviors stay intact (FR-018).

**Scale/Scope**:
- Folders up to 10,000+ photos; days up to 2,000 photos.
- 4 zoom levels.
- 2 core modules, 1 custom layout, 3 new views (section header, scrubber, selection bar), and
  changes to the grid, menus and model.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

Checked against Constitution v1.0.0.

| Rule | Status | How this plan complies |
|---|---|---|
| **I. Local-first**: offline, no data leaves the Mac | ✅ Pass | Only grid behavior changes; cloud features are explicitly out of scope (spec Assumptions) |
| **II. Originals never modified**; app data outside photo folders | ✅ Pass | Read-only display changes. New state (`zoomLevel`, `captureUTCOffset`) lives in Application Support (R7) |
| **III. Performance budgets** | ✅ Pass (design) | O(n) layout benchmarked at 10,000 photos (R1, R9); reuses the recycling, prefetch and LIFO thumbnail pipeline (R2); anchored re-flow (R4, R8); a new `timeline-layout` metric alongside the unchanged scan metrics |
| **III.** Off the main thread / 50 ms | ✅ Pass | Layout is a ≤ 16 ms pure computation; decoding stays off the main thread |
| **IV. Styles are deterministic data** | ✅ Pass | Not affected. Styled thumbnails and chips render as in 002 |
| **V. Pragmatic testing** | ✅ Pass | Grouping, layout, offsets and persistence are covered by unit tests. UI interaction is checked manually, as the constitution allows |
| **Platform**: color, metadata, naming | ✅ Pass | Not affected. Capture offsets are read, never written |
| **Workflow** | ✅ Pass | Build, tests and benchmarks before landing ([quickstart.md](quickstart.md)) |

**Gate result (pre-research)**: PASS. No violations.

**Gate result (post-design re-check)**: PASS. The new persisted keys are optional additions that
older builds ignore, and the default-sort change applies only to folders with no saved state.
Nothing writes outside Application Support.

## Project Structure

### Documentation (this feature)

```text
specs/003-timeline-gallery/
├── plan.md              # This file
├── research.md          # Decisions R1–R9
├── data-model.md        # DateSection, ZoomLevel, layout output, TimelinePosition, selection anchor
├── quickstart.md        # Validation guide
├── contracts/
│   ├── timeline-layout.md          # Layout rules (row building, clamps, last row, headers, zoom table)
│   ├── folder-state-additions.md   # zoomLevel, captureUTCOffset, default sort
│   └── ui-commands-delta.md        # Zoom shortcuts, toolbar control, circles, selection bar, scrubber
├── checklists/requirements.md
└── tasks.md             # Phase 2 (/speckit-tasks)
```

### Source Code (changes to the existing layout)

```text
Sources/PhotoshipCore/
├── Library/
│   ├── Models.swift                 # CHANGED: Photo.captureUTCOffset; ZoomLevel enum
│   ├── PhotoMetadataReader.swift    # CHANGED: read OffsetTimeOriginal / OffsetTime into captureUTCOffset
│   ├── JPEGHeaderReader.swift       # CHANGED: same, kept identical to ImageIO
│   ├── TimelineGrouping.swift       # NEW: DateSection building (day, month, all) by local capture day
│   └── TimelineLayout.swift         # NEW: justified rows, clamps, headers, anchors (pure)
└── Persistence/FolderStateStore.swift  # CHANGED: zoomLevel (migrates from thumbnailSize), captureUTCOffset, desc default

Sources/Photoship/
├── AppModel.swift                   # CHANGED: zoomLevel, selection anchor, section selection, selection-mode helpers
├── Grid/
│   ├── PhotoGridView.swift          # CHANGED: sectioned diffable data, custom layout, anchors, pinch, selection mode
│   ├── TimelineCollectionLayout.swift  # NEW: NSCollectionViewLayout over TimelineLayout, pinned headers
│   ├── PhotoGridItem.swift          # CHANGED: aspect-fill to frame, check circle, hover tracking
│   ├── SectionHeaderView.swift      # NEW: date label + header check circle
│   ├── TimelineScrubber.swift       # NEW: year/month scrubber overlay
│   └── SelectionBar.swift           # NEW: "N selected", Styles, Export, Clear
├── Commands/AppCommands.swift       # CHANGED: View ▸ Zoom In/Out ⌘= ⌘−, ⌘1–⌘4 zoom levels
└── PhotoshipApp.swift               # CHANGED: toolbar zoom control; selection bar placement

Sources/photoship-bench/
├── Harness.swift                    # CHANGED: --count for --generate
└── Metrics/TimelineMetrics.swift    # NEW: timeline-layout

Tests/PhotoshipCoreTests/
├── Library/TimelineGroupingTests.swift   # NEW
├── Library/TimelineLayoutTests.swift     # NEW
├── Library/PhotoMetadataReaderTests.swift  # CHANGED: offsets
├── Library/JPEGHeaderReaderTests.swift   # CHANGED: offsets match ImageIO
└── Persistence/FolderStateStoreTests.swift # CHANGED: zoomLevel migration, desc default, offset round-trip
```

**Structure Decision**: Same SwiftPM package. All the geometry and grouping logic lives in
`PhotoshipCore` as pure functions, which is the part most likely to have subtle bugs and so the
part that gets tested. The app layer adapts those results to `NSCollectionView` and adds the
interaction views.

## Complexity Tracking

> **Fill ONLY if Constitution Check has violations that must be justified**

No violations. Nothing to justify.
