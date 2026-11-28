# Phase 0 Research: Timeline Gallery

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md) | **Date**: 2026-11-28

This builds on feature 001's grid: an `NSCollectionView` with recycled items, prefetch, native
multi-selection and diffable updates (001 research R7). Only new or changed decisions are
recorded here.

---

## R1. Computing the justified layout

**Decision**: Use a pure-Swift `TimelineLayout` in `PhotoshipCore`, so it can be tested without
any UI. Its inputs are the date sections (each a list of photo aspect ratios), the container
width, the zoom level's target row height, the spacing and the header height. Its output is a
frame for every photo and every section header, plus the total height.

The algorithm, per section:
1. **Clamp each aspect ratio** (width ÷ height) to between 0.4 and 4.0. These are the spec's
   1:2.5 and 4:1 panorama limits.
2. **Build rows greedily:** add photos while the row's natural width at the target height
   (sum of aspect × height, plus gaps) is less than the container width.
3. **Close the row** when it reaches or passes the width. Scale its height so the row fills the
   width exactly: h = (W − gaps) ÷ Σ aspect. The result never goes above 1.5× the target height.
4. **The section's last unfilled row** keeps the target height and is left-aligned (FR-004).
5. **Each section starts** with a header frame of fixed height.

This is O(n): 10,000 photos lay out in well under 10 ms. Because it's deterministic and
headless, unit tests can assert exact widths, row heights and clamping.

**Rationale**: FR-004 and FR-005, and SC-003 (re-flow within 0.2 s). Keeping the math out of the
view makes it testable (Constitution V) and cheap to rerun on every width or zoom change.

**Alternatives considered**:
- **Linear-partition "optimal" breaking** (the Knuth-Plass style used by some galleries):
  slightly better-balanced rows, but O(n²) per section. A day with 2,000 photos would cost too
  much on every resize.
- **Fixed aspect buckets:** visibly uneven, and photos would still be cropped.

## R2. Rendering the layout

**Decision**: Keep `NSCollectionView`, which gives recycling, prefetch, selection and drag
selection. Replace `NSCollectionViewFlowLayout` with a custom `TimelineCollectionLayout`
(`NSCollectionViewLayout` subclass) that:
- runs `TimelineLayout` in `prepare()`;
- answers `layoutAttributesForElements(in:)` by binary search over sorted row bounds;
- serves section headers as supplementary views (`NSCollectionView.elementKindSectionHeader`);
- **pins** the header of the section at the top of the view, by returning
  `shouldInvalidateLayout(forBoundsChange:) == true` and recomputing only the header frames
  (FR-006).

Data moves from one section to many (`NSDiffableDataSourceSnapshot<SectionID, PhotoID>`).

**Rationale**: Reuses feature 001's tested grid machinery: recycling, prefetch at about
2 screens, LIFO thumbnail decoding and cancellation. That keeps SC-002 (60 fps at 10,000
photos) within reach. Only the geometry changes.

**Alternatives considered**:
- **SwiftUI `Layout` in a `LazyVStack`:** custom layouts in SwiftUI aren't lazy, so all 10,000
  views would be created.
- **A hand-rolled scroll view of layers:** reimplements recycling and selection for no gain.

## R3. Grouping by local capture day

**Decision**: A pure `TimelineGrouping` in `PhotoshipCore` groups the sorted photos into
`DateSection`s by **local capture day** (or **month** at the Month zoom level).

**Local day**: the calendar day in the time zone the photo was taken in.
- When EXIF has `OffsetTimeOriginal` or `OffsetTime`, that offset is used.
- Otherwise the Mac's current time zone is used, matching how 001 already parses EXIF dates
  without an offset.

To make that possible, `Photo` gains `captureUTCOffset: Int?` (seconds). It's filled by both
metadata readers and stored in the folder's metadata index as an **optional** key, so old index
entries without it fall back to the current time zone with no migration.

**Section ID**: `"day:2024-06-01"`, `"month:2024-06"`, or `"all"` for File Name sorting (FR-007).

**Rationale**: The spec's edge case says a photo belongs to "the day of its local capture time",
not the viewer's time zone. Photos taken abroad shouldn't move to a different day when you look
at them at home.

**Alternatives considered**: Grouping in the current time zone only (wrong for travel photos).
Grouping by UTC (wrong for nearly everyone).

## R4. Zoom levels and pinch

**Decision**: Four zoom levels with these target row heights and gaps:

| Level | Row height | Gap | Grouping |
|---|---|---|---|
| Large | 280 pt | 4 pt | day |
| Medium (default) | 180 pt | 3 pt | day |
| Small | 110 pt | 2 pt | day |
| Month | 64 pt | 1 pt | month |

- **Pinch:** a `magnify(with:)` override on the collection view accumulates the magnification
  and steps one level each time it crosses ±0.35, so a single pinch gesture can move more than
  one level.
- **Keyboard and toolbar:** ⌘= and ⌘− step levels; ⌘1 to ⌘4 jump to a level (FR-009); a toolbar
  segmented control does the same.
- **Keeping your place (FR-010):** before a zoom, the layout records an **anchor**: the photo
  under the pointer for a pinch, otherwise the first photo in view, plus its offset within the
  visible area. After re-layout, it scrolls so that photo sits at the same offset.
- **Thumbnail sizes:** the thumbnail pixel size follows each level's row height (× backing scale,
  capped at 512 px, as in 001). Month uses about 128 px thumbnails, so it costs less memory than
  feature 001's Small.

**Rationale**: Discrete levels give stable layouts and predictable thumbnail cache keys. Snapping
on a threshold matches how pinch zoom works in common photo apps.

**Alternatives considered**: Continuous zoom (every frame changes the layout and thumbnail sizes,
which hurts the 60 fps and cache goals).

## R5. Scrubber

**Decision**: A custom AppKit `TimelineScrubber` view layered over the right edge of the scroll
view.
- **Markers:** taken from the layout as (year or month, content y). Year labels are placed at
  their section's y as a fraction of the total content height. Since content height grows with
  photo count, labels are spaced in proportion to how many photos each year has (FR-012).
- **Hover:** shows a bubble with the month and year of the section at that position.
- **Click or drag:** sets the scroll position directly; the change is immediate, with no
  animation while dragging.
- **When shown:** only when the photos span more than one month. With File Name sorting it shows
  first letters instead of dates.

**Rationale**: FR-012 and SC-004 (a jump shows that month within 0.3 s). Thumbnails at the target
position load through the existing LIFO decoder, which serves newly visible tiles first.

**Alternatives considered**: The standard scroller only, which has no time labels and makes
jumping imprecise.

## R6. Check-circle selection

**Decision**:
- **Circles on photos:** `PhotoGridItem` adds a check-circle subview, visible on hover (through a
  tracking area) or whenever the selection isn't empty. A click inside the circle's rectangle
  toggles that item through the coordinator, without opening the viewer (FR-013).
- **Selection mode:** while the selection isn't empty, `GridCollectionView.mouseDown` intercepts
  unmodified clicks on items and toggles them instead of the native "select only this" behavior.
  ⇧-click selects the range from the **anchor** (the last item clicked) to the clicked item in
  flat timeline order, across sections (FR-015). ⌘-click, rubber-band selection, ⌘A and the
  keyboard keep their native behavior (FR-017).
- **Header circles:** shown on hover; clicking toggles all of the section's photos (FR-014). A
  header shows its circle as filled, partial or empty.
- **Selection bar:** a SwiftUI bar along the top of the grid while the selection isn't empty. It
  shows "N selected", plus Styles, Export and ✕ (FR-016). Esc clears the selection, as in 001.

**Rationale**: It works the way people expect from photo libraries while keeping one selection
model. `AppModel.selection` stays the single source of truth, so styling and export (001, 002)
work unchanged.

**Alternatives considered**: A separate "select mode" toggle button (an extra step, and not how
the reference behaves).

## R7. Persistence and defaults

**Decision**: Add optional keys to `folders/<folderID>.json`, so its `schemaVersion` stays 1:
- `zoomLevel`: `large`, `medium`, `small` or `month`. When absent, it migrates from the existing
  `thumbnailSize` (small, medium or large map to the same names); otherwise it's `medium`.
- the per-photo index entry gains `captureUTCOffset`.

`thumbnailSize` is still written for older builds.

**Default sort**: newly created folder state defaults to `captureDateDescending`. Existing files
always contain `sortOrder`, so existing folders keep their saved order, as the spec requires.

**Rationale**: No migration step, nothing breaks for older builds, and the spec's default rule
holds.

## R8. Keeping your place during live updates

**Decision**: Before applying a new snapshot, from the folder watcher or a re-sort, the
coordinator records the timeline position: the first fully visible photo and its offset. After
the layout updates, it restores that position when the photo still exists, or the nearest
surviving neighbor otherwise. Photos inserted above the view therefore don't push the view down.

**Rationale**: The spec's "files added while the folder is open" edge case, and FR-005.

## R9. Performance verification

**Decision**:
- **New `timeline-layout` metric in `photoship-bench`:** groups and lays out 10,000 synthetic
  photos (mixed aspect ratios, 400 days) at 1,400 pt width for each zoom level, and reports the
  worst. Budget: **16 ms**, so a re-flow fits in one frame and the main thread stays well under
  the 50 ms limit (Constitution III, SC-003).
- **Unchanged checks:** `scan-cold` and `scan-warm` must not move, since the first screen now
  goes through grouping and layout (SC-001).
- **Manual checks:** scrolling smoothness and zoom anchoring, using the debug FPS overlay and a
  10,000-photo folder. `photoship-bench --generate` gains `--count 10000`, made of APFS clones so
  it uses little disk.

**Rationale**: Constitution III requires a benchmark for every budgeted interaction this feature
changes.

## R10. Benchmark results (added at implementation)

Full `photoship-bench` run on the reference machine (MacBook Air M1, 8 GB, 2026-11-28),
results in [bench-results.json](bench-results.json). Every metric is within budget.

**`timeline-layout`: 8 ms against a 16 ms budget.** The first version took 92 ms. The layout
itself was only 1.7 ms; grouping was the cost:
- a `DateFormatter` was built per section heading (about 0.2 ms each, × 400);
- a `String(format:)` key was built for every photo.

Grouping now makes its three formatters once, keys sections by integer (yyyymmdd), and reuses
one calendar for photos without an offset.

**First-screen budgets are unchanged** by grouping and layout: `scan-cold` 585 ms and
`scan-warm` 222 ms.

**Two other metrics moved, but this was noise, not a regression.** In the full run,
`viewer-open` (74 ms, previously 64) and `panel-previews` (77 ms, previously 55) came out
higher, even though this feature changes neither code path. A rerun of just those two with 9
runs each gave 59 ms and 47 ms, at or below the feature 002 numbers. The difference was thermal
throttling on the fanless reference machine after back-to-back benchmark runs.
