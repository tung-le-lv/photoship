---

description: "Task list for Timeline Gallery"
---

# Tasks: Timeline Gallery

**Input**: Design documents from `/specs/003-timeline-gallery/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md),
[data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: Included for the pure core logic that Constitution V asks to cover: grouping, the
justified layout, anchors, selection ranges, capture offsets and folder-state persistence. Grid
interaction (pinch, check circles, scrubber, pinned headers) is checked through the manual
scenarios in [quickstart.md](quickstart.md). Testing is pragmatic: write each test alongside or
right after its code, and make it pass before the phase checkpoint.

**Organization**: Tasks are grouped by user story so each can be delivered and checked on its own.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: The user story this belongs to (US1, US2, US3)
- Paths are relative to the repository root, following [plan.md](plan.md#source-code-changes-to-the-existing-layout)

---

## Phase 1: Setup

- [X] T001 Add a `--count <n>` option to `--generate` in `Sources/photoship-bench/Harness.swift`
  and `Sources/photoship-bench/main.swift`:
  - the default stays 1,000, using the same APFS-clone strategy;
  - `--count 10000` creates `~/Library/Caches/photoship-bench/folder-10000/` for the
    10,000-photo checks (research R9);
  - generated dates span at least 4 years, so the scrubber and Month level have content.

  Update `specs/001-photo-style-viewer/contracts/benchmark-cli.md` with the option.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Capture offsets, zoom level persisted per folder, and newest-first defaults. Every
story builds on these.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

- [X] T002 Update `Sources/PhotoshipCore/Library/Models.swift`:
  - add `ZoomLevel`, with cases `large`, `medium`, `small` and `month`, plus each level's row
    height, gap and grouping, and `zoomedIn` / `zoomedOut` neighbors, all as in data-model.md
    ZoomLevel;
  - add `Photo.captureUTCOffset` (data-model.md `Photo.captureUTCOffset`), with `localDay` and
    `localMonth` helpers that return `DateComponents`;
  - add `PhotoFolder.zoomLevel` (data-model.md `PhotoFolder.zoomLevel`);
  - change the `PhotoFolder` default sort to newest first (data-model.md `PhotoFolder.sortOrder`).
- [X] T003 [P] Read EXIF offsets into data-model.md `Photo.captureUTCOffset` in
  `Sources/PhotoshipCore/Library/PhotoMetadataReader.swift`:
  - `OffsetTimeOriginal` with `DateTimeOriginal`, or `OffsetTime` with the TIFF `DateTime`;
  - reuse the existing `timeZone(fromOffset:)` parser;
  - set it in `makePhoto`.
- [X] T004 [P] Do the same in `Sources/PhotoshipCore/Library/JPEGHeaderReader.swift`: parse EXIF
  tags 0x9010 and 0x9011 into the offset, so the result stays identical to the ImageIO reader.
- [X] T005 Update `Sources/PhotoshipCore/Persistence/FolderStateStore.swift`, following
  [contracts/folder-state-additions.md](contracts/folder-state-additions.md):
  - **`IndexedPhoto`:** store and restore data-model.md `Photo.captureUTCOffset`;
  - **`FolderStateFile`:**
    - add the optional `zoomLevel` key (data-model.md `PhotoFolder.zoomLevel`), migrating from
      `thumbnailSize` when absent;
    - keep writing `thumbnailSize`, with Month written as `small`;
    - default `sortOrder` to `captureDateDescending` only when the key is absent
      (data-model.md `PhotoFolder.sortOrder`);
  - **Store:** add `zoomLevel` and `setZoomLevel(_:)`.
- [X] T006 Add `zoomLevel` to `FolderSession.Snapshot` and `setZoomLevel(_:)` to the actor in
  `Sources/PhotoshipCore/Library/FolderSession.swift`, mirroring `setThumbnailSize`.
- [X] T007 [P] Extend `Tests/PhotoshipCoreTests/Library/PhotoMetadataReaderTests.swift` and
  `Tests/PhotoshipCoreTests/Library/JPEGHeaderReaderTests.swift`:
  - add a fixture with `OffsetTimeOriginal` "+09:00" to `scripts/make-fixtures.swift`
    (`metadata/offset-tokyo.jpg`), then regenerate the fixtures;
  - assert data-model.md `Photo.captureUTCOffset` is 32400 and `localDay` is the Tokyo date;
  - assert that files without an offset give `nil`;
  - assert the fast reader still equals ImageIO.
- [X] T008 [P] Extend `Tests/PhotoshipCoreTests/Persistence/FolderStateStoreTests.swift`:
  - a `zoomLevel` round-trip;
  - migration from `"thumbnailSize": "large"` gives `.large`;
  - a missing file defaults to `captureDateDescending`, while a file with
    `captureDateAscending` keeps it;
  - `captureUTCOffset` survives the index round-trip.
- [X] T009 Add `zoomLevel` to `Sources/Photoship/AppModel.swift`, read from snapshots, with
  `setZoomLevel(_:)`. Thumbnail pixel sizes come from `ZoomLevel` row heights, capped at 512 as
  in 001. Keep `setThumbnailSize` as a wrapper that maps to the zoom level.

**Checkpoint**: All existing tests plus T007 and T008 pass. The app still shows the old grid.

---

## Phase 3: User Story 1 - Browse photos as a dated timeline (Priority: P1) 🎯 MVP

**Goal**: Dated, newest-first sections with pinned headings and uncropped, justified rows that
re-flow with the window.

**Independent Test**: This is Scenario A in [quickstart.md](quickstart.md): day headings newest
first, no cropping, full-width rows, re-flow keeps your place, pinned heading, and viewer order.

### Tests for User Story 1

- [X] T010 [P] [US1] Write `Tests/PhotoshipCoreTests/Library/TimelineGroupingTests.swift`
  (data-model.md `DateSection.id`, `DateSection.kind`, `DateSection.date`, `DateSection.title`,
  `DateSection.photoIDs`):
  - day sections in descending and ascending order;
  - month sections at `.month`;
  - one `.all` section for `fileName` sorting;
  - photos 23:30 at +09:00 and 23:30 at −05:00 land on their local days;
  - undated and unreadable photos are grouped by modification day;
  - flattening the sections equals the sorted photos;
  - titles: "Sat, 1 Jun" for the current year, with the year otherwise, and "June 2024".
- [X] T011 [P] [US1] Write `Tests/PhotoshipCoreTests/Library/TimelineLayoutTests.swift`, one test
  per rule in [contracts/timeline-layout.md](contracts/timeline-layout.md) (data-model.md
  `LayoutResult.itemFrames`, `LayoutResult.headerFrames`, `LayoutResult.rows`,
  `LayoutResult.contentHeight`, `LayoutResult.markers`):
  - full rows span exactly `W_inner`, and their right edges are pixel-exact;
  - clamping to 0.4…4.0;
  - the tall-row guard;
  - the last row at `H`, left-aligned;
  - headers and section spacing;
  - determinism;
  - minimum density at 800 pt;
  - anchor round-trip (data-model.md `TimelinePosition.photoID`, `TimelinePosition.offset`)
    across a width change;
  - binary-search visibility matching a linear scan;
  - year markers ordered by y.

### Implementation for User Story 1

- [X] T012 [P] [US1] Create `Sources/PhotoshipCore/Library/TimelineGrouping.swift` (research R3):
  `DateSection` and `TimelineGrouping.sections(photos:sortOrder:zoom:calendar:now:)`, following
  data-model.md DateSection (`DateSection.id`, `DateSection.kind`, `DateSection.title`,
  `DateSection.photoIDs`).
- [X] T013 [P] [US1] Create `Sources/PhotoshipCore/Library/TimelineLayout.swift` (research R1),
  implementing every rule in [contracts/timeline-layout.md](contracts/timeline-layout.md):
  - **Output:** `LayoutResult` (data-model.md `LayoutResult.itemFrames`,
    `LayoutResult.headerFrames`, `LayoutResult.rows`, `LayoutResult.contentHeight`,
    `LayoutResult.markers`).
  - **Visibility:** `items(in rect:)`, found by binary search over rows.
  - **Anchors:** `position(at:)` and `offset(for:)` (data-model.md `TimelinePosition.photoID`,
    `TimelinePosition.offset`).
  - **Pinning:** `pinnedHeaderFrame(for:scrollY:)`.
- [X] T014 [US1] Create `Sources/Photoship/Grid/TimelineCollectionLayout.swift`, an
  `NSCollectionViewLayout` subclass (research R2). It:
  - holds the sections and aspect ratios;
  - runs `TimelineLayout` in `prepare()`;
  - serves item attributes from `LayoutResult` and header attributes as
    `elementKindSectionHeader`, pinned using `pinnedHeaderFrame`;
  - returns `shouldInvalidateLayout(forBoundsChange:)` true, re-pinning headers only on scroll
    and recomputing the full layout on width change;
  - reports `collectionViewContentSize`.

  Depends on T013.
- [X] T015 [P] [US1] Create `Sources/Photoship/Grid/SectionHeaderView.swift`, an
  `NSView` that conforms to `NSCollectionViewElement`. It shows data-model.md `DateSection.title`
  in a semibold label on an opaque background, so pinned headings cover the rows beneath them,
  and leaves a leading slot for the circle added in US3.
- [X] T016 [US1] Rework `Sources/Photoship/Grid/PhotoGridView.swift`:
  - **Data:** `NSDiffableDataSourceSnapshot<String, PhotoID>` with one section per `DateSection`,
    built through `TimelineGrouping` from `model.photos`, `model.sortOrder` and `model.zoomLevel`.
  - **Layout:** replace the flow layout with `TimelineCollectionLayout`, register
    `SectionHeaderView`, and pass aspect ratios from `Photo.pixelWidth` and `pixelHeight`.
  - **Keeping your place** (research R8): record the `TimelinePosition` before width changes and
    snapshot updates, and restore it afterwards.
  - **Unchanged:** keep prefetch, reloads for changed items, selection sync, focus and
    scroll-to-photo working.
- [X] T017 [US1] Update `Sources/Photoship/Grid/PhotoGridItem.swift`: the thumbnail fills its
  frame with aspect fill (cropped only for photos clamped by the layout), with no inset box or
  square background. The "Can't open" tile keeps its placeholder, and the chip and selection
  appearance work at small sizes; hide the chip at the `.month` zoom level.
- [X] T018 [P] [US1] Create `Sources/photoship-bench/Metrics/TimelineMetrics.swift` with
  `timeline-layout`: 10,000 synthetic photos (mixed aspects, 400 days) grouped and laid out at
  1,400 pt for each zoom level, reporting the worst against 16 ms (research R9). Register it in
  `Sources/photoship-bench/Harness.swift`.

**Checkpoint**: T010 and T011 pass. Scenario A passes. `timeline-layout` ≤ 16 ms, and
`scan-cold` and `scan-warm` are unchanged. This is the MVP.

---

## Phase 4: User Story 2 - Zoom the grid and jump through time (Priority: P2)

**Goal**: Four zoom levels by pinch, keyboard and toolbar, keeping your place; plus the scrubber.

**Independent Test**: This is Scenario B in [quickstart.md](quickstart.md).

- [X] T019 [US2] Update `Sources/Photoship/Commands/AppCommands.swift`, following
  [contracts/ui-commands-delta.md](contracts/ui-commands-delta.md#view-menu):
  - replace View ▸ Thumbnail Size with Zoom In (⌘=), Zoom Out (⌘−), and Zoom ▸ Large, Medium,
    Small and Month (⌘1 to ⌘4), all calling `model.setZoomLevel`;
  - disable Zoom In and Zoom Out at the ends of data-model.md ZoomLevel order.
- [X] T020 [P] [US2] Add a toolbar zoom segmented control (four icons) to
  `Sources/Photoship/PhotoshipApp.swift`, bound to `model.zoomLevel` and shown only while the grid
  is visible.
- [X] T021 [US2] Add zoom anchoring and pinch in `Sources/Photoship/Grid/PhotoGridView.swift`
  (research R4):
  - **Keyboard and toolbar zoom:** keep the first visible photo's `TimelinePosition`.
  - **Pinch:** override `magnify(with:)` in `GridCollectionView` to accumulate magnification and
    step a level at ±0.35. The anchor is the photo under the pointer, at the pointer's offset.
- [X] T022 [P] [US2] Create `Sources/Photoship/Grid/TimelineScrubber.swift`, an `NSView` overlay
  (research R5). It:
  - draws year labels (and month ticks at `.month`) from data-model.md `LayoutResult.markers`;
  - shows a month and year bubble on hover;
  - calls back on click or drag with a content y;
  - is semi-transparent until hovered;
  - shows letter markers for the `.all` section.
- [X] T023 [US2] Put the scrubber over the right edge of the scroll view in
  `Sources/Photoship/Grid/PhotoGridView.swift`. It is shown only when the photos span more than
  one month (or for `fileName` sorting with more than one letter). Narrow the layout's container
  width by the 16 pt gutter while it is shown. Click and drag scroll immediately, without
  animation.

**Checkpoint**: Scenario B passes. Zoom is remembered per folder.

---

## Phase 5: User Story 3 - Select photos with check circles (Priority: P3)

**Goal**: Hover circles, a selection mode where clicks toggle, ⇧ ranges across days,
whole-section selection, and a selection bar.

**Independent Test**: This is Scenario C in [quickstart.md](quickstart.md).

### Tests for User Story 3

- [X] T024 [P] [US3] Write `Tests/PhotoshipCoreTests/Library/TimelineSelectionTests.swift`:
  - the range between an anchor and a target in flattened order, forward and backward and across
    sections;
  - a section toggle selects all when none or some are selected, and deselects all when all are
    selected;
  - section state `.none`, `.some` or `.all` (data-model.md `DateSection.photoIDs`).

### Implementation for User Story 3

- [X] T025 [P] [US3] Create `Sources/PhotoshipCore/Library/TimelineSelection.swift`:
  `range(from:to:in order:)`, `toggleSection(_:selection:)` and `state(of:selection:)`. These are
  pure functions used by the grid.
- [X] T026 [US3] Add to `Sources/Photoship/AppModel.swift`:
  - `selectionAnchor` (data-model.md `SelectionAnchor`, `AppModel.selectionAnchor`);
  - `toggleSelection(_:)`;
  - `extendSelection(to:)`, which uses `TimelineSelection.range`;
  - `toggleSection(_:)`;
  - `isSelectionMode` (true when the selection isn't empty).

  Clearing the selection also clears the anchor.
- [X] T027 [US3] Update `Sources/Photoship/Grid/PhotoGridItem.swift`:
  - a check-circle subview in the top-left corner, empty or filled, visible on hover through an
    `NSTrackingArea`, or always while in selection mode;
  - a `circleHit(_ point:)` hook;
  - accessibility labels "Select …" and "Deselect …".
- [X] T028 [US3] Handle selection-mode clicks in `GridCollectionView.mouseDown` in
  `Sources/Photoship/Grid/PhotoGridView.swift`, following
  [contracts/ui-commands-delta.md](contracts/ui-commands-delta.md#grid-interaction):
  - a click on a circle toggles without opening the viewer;
  - in selection mode, an unmodified click toggles;
  - in selection mode, ⇧-click calls `extendSelection(to:)`;
  - ⌘-click, rubber-band selection and double-click keep their native or 001 behavior.

  Sync the selection to the collection view as before.
- [X] T029 [US3] Update `Sources/Photoship/Grid/SectionHeaderView.swift`: add a header check
  circle, shown on hover or in selection mode, filled, partial or empty from
  `TimelineSelection.state`. Clicking it calls `model.toggleSection`. Label it "Select all photos
  from *date*" for accessibility.
- [X] T030 [P] [US3] Create `Sources/Photoship/Grid/SelectionBar.swift`: ✕ (Clear),
  "*N* selected", **Styles** (opens the style panel) and **Export…** (`model.beginExport()`).
  Overlay it at the top of `BrowserView` in `Sources/Photoship/PhotoshipApp.swift` while the
  selection isn't empty, replacing the old "*N* selected" toolbar status item.

**Checkpoint**: T024 passes. Scenario C passes. Batch styling and export from the selection bar
work as in 001 and 002.

---

## Phase 6: Polish & Cross-Cutting Concerns

- [X] T031 [P] Make the scrubber an adjustable accessibility element (value "June 2024";
  increment and decrement move one month) in `Sources/Photoship/Grid/TimelineScrubber.swift`,
  following [contracts/ui-commands-delta.md](contracts/ui-commands-delta.md#accessibility).
- [X] T032 [P] Update the docs:
  - mark the Thumbnail Size rows in `specs/001-photo-style-viewer/contracts/ui-commands.md` as
    superseded by [contracts/ui-commands-delta.md](contracts/ui-commands-delta.md);
  - add a "Gallery" line to `README.md`;
  - extend `Sources/Photoship/Diagnostics/DebugLaunch.swift` with `-PhotoshipZoomLevel <level>`
    for scripted snapshots.
- [X] T033 Run `swift run -c release photoship-bench` (full, on the reference machine) and save
  the results to `specs/003-timeline-gallery/bench-results.json`. Fix or justify any regression
  over 10% (Constitution III).
- [X] T034 Run `swift test` over `Tests/PhotoshipCoreTests/`; every 001, 002 and 003 test must
  pass (FR-018, SC-008).
- [ ] T035 Run manual scenarios A to C and the UI performance checks in
  `specs/003-timeline-gallery/quickstart.md`, using `scripts/bundle-app.sh` and
  `build/Photoship.app`, including the 10,000-photo folder from T001.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (T001)** is independent. It is needed only for the 10,000-photo checks.
- **Foundational:** T002 → T003, T004 and T005 (parallel) → T006 → T007 and T008 (parallel) →
  T009.
- **US1:** T010 to T013 can run in parallel (the tests with their code). Then T013 → T014 → T016,
  with T015 before T016 and T017 after T016. T018 can run any time after T013.
- **US2:** after US1. Order T019, then T020 in parallel, then T021, with T022 in parallel, then
  T023.
- **US3:** T024 and T025 first (pure). Then T026 → T027 → T028 → T029; T030 in parallel after
  T026.
- **Polish:** after the stories.

### User Story Dependency Graph

```text
Setup ─► Foundational ─► US1 (timeline: MVP) ─► US2 (zoom + scrubber) ─► US3 (check circles) ─► Polish
                              (T024/T025 pure selection logic can start right after Foundational)
```

### Shared Files (run tasks on them sequentially, in ID order)

- `Sources/Photoship/Grid/PhotoGridView.swift`: T016 → T021 → T023 → T028
- `Sources/Photoship/Grid/PhotoGridItem.swift`: T017 → T027
- `Sources/Photoship/Grid/SectionHeaderView.swift`: T015 → T029
- `Sources/Photoship/AppModel.swift`: T009 → T026
- `Sources/Photoship/PhotoshipApp.swift`: T020 → T030
- `Sources/photoship-bench/Harness.swift`: T001 → T018

### Parallel Opportunities

- **Foundational:** T003, T004 and T005; then T007 and T008.
- **US1:** T010, T011, T012, T013 and T015, with T018 after T013.
- **US2:** T020 and T022 alongside T019 and T021.
- **US3:** T024, T025 and T030.

---

## Parallel Example: User Story 1

```bash
Task: "TimelineGroupingTests (T010) in Tests/PhotoshipCoreTests/Library/TimelineGroupingTests.swift"
Task: "TimelineLayoutTests (T011) in Tests/PhotoshipCoreTests/Library/TimelineLayoutTests.swift"
Task: "TimelineGrouping (T012) in Sources/PhotoshipCore/Library/TimelineGrouping.swift"
Task: "TimelineLayout (T013) in Sources/PhotoshipCore/Library/TimelineLayout.swift"
Task: "SectionHeaderView (T015) in Sources/Photoship/Grid/SectionHeaderView.swift"
```

## Parallel Example: User Story 3

```bash
Task: "TimelineSelectionTests (T024) in Tests/PhotoshipCoreTests/Library/TimelineSelectionTests.swift"
Task: "TimelineSelection (T025) in Sources/PhotoshipCore/Library/TimelineSelection.swift"
Task: "SelectionBar (T030) in Sources/Photoship/Grid/SelectionBar.swift"
```

---

## Implementation Strategy

### MVP First (User Story 1)

1. Setup and Foundational. Nothing visible changes yet.
2. US1: the dated, justified timeline with pinned headings.
3. **Stop and validate**: run the grouping and layout tests, `timeline-layout`, and Scenario A.

### Incremental Delivery

1. US1 → the timeline.
2. US2 → zoom levels and the scrubber.
3. US3 → check circles, whole-day selection and the selection bar.

Commit to `main` at each green checkpoint, following the constitution's workflow.

---

## Notes

- **[P]:** the task touches different files and has no dependencies on incomplete tasks.
- **Constraints:** field and rule constraints live in [data-model.md](data-model.md) and
  [contracts/timeline-layout.md](contracts/timeline-layout.md); tasks cite them rather than
  restating them.
- **One addition to plan.md's file list:** `TimelineSelection.swift` (T025). The selection range
  and section toggle logic is pulled into the core library so it can be unit-tested
  (Constitution V).
