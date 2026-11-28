# Data Model: Timeline Gallery

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md) | **Date**: 2026-11-28

This extends [feature 001's data model](../001-photo-style-viewer/data-model.md). Entities not
listed here are unchanged.

```text
PhotoFolder 1 ── zoomLevel
Photo (sorted) ──grouped by TimelineGrouping──► DateSection (1..n) ──TimelineLayout──► LayoutResult
AppModel.selection ── SelectionAnchor
Grid scroll position ── TimelinePosition
```

---

## Photo (changed)

| Field | Change |
|---|---|
| `captureUTCOffset` | **New.** `Int?`, in seconds. The UTC offset the photo was taken in, from EXIF `OffsetTimeOriginal` (or `OffsetTime` for a TIFF `DateTime`). `nil` when absent |

**Rule (local capture day)**: `Photo.localDay` is the calendar day of `Photo.sortDate` in the time
zone with offset `captureUTCOffset`, or the Mac's current time zone when it's `nil`.
`Photo.localMonth` is the same at month precision.

## ZoomLevel (new)

| Value | Target row height | Gap | Grouping | Shortcut |
|---|---|---|---|---|
| `large` | 280 pt | 4 pt | day | ⌘1 |
| `medium` (default) | 180 pt | 3 pt | day | ⌘2 |
| `small` | 110 pt | 2 pt | day | ⌘3 |
| `week` | 84 pt | 2 pt | week | ⌘4 |
| `month` | 64 pt | 1 pt | month | ⌘5 |
| `year` | 44 pt | 1 pt | year | ⌘6 |

**Rules**:
- Ordered `large > medium > small > week > month > year`. Zoom out (⌘−) moves right in that order
  and zoom in (⌘=) moves left, stopping at the ends. (`week` and `year` were added after
  implementation, at the user's request.)
- A week starts on the locale's first weekday and is found from each photo's local capture day,
  so a week spanning New Year stays one section.
- Stored per folder as `PhotoFolder.zoomLevel`
  ([contracts/folder-state-additions.md](contracts/folder-state-additions.md)).

## PhotoFolder (changed)

| Field | Change |
|---|---|
| `zoomLevel` | **New.** A `ZoomLevel`, replacing `thumbnailSize` for the grid. When absent, it migrates from `thumbnailSize` (small → small, medium → medium, large → large) |
| `sortOrder` | **Default changes** to `captureDateDescending` for new folder state only. Saved values are kept |

## DateSection (new)

| Field | Type | Notes |
|---|---|---|
| `id` | `String` | `"day:YYYY-MM-DD"`, `"week:YYYY-MM-DD"` (the week's first day), `"month:YYYY-MM"`, `"year:YYYY"`, or `"all"` (File Name sort) |
| `kind` | `.day`, `.month` or `.all` | Set by the zoom level and sort order |
| `date` | `DateComponents?` | Year, month and day (day omitted for month). `nil` for `.all` |
| `title` | `String` | Day: "Sat, 1 Jun", or "Sat, 1 Jun 2024" when the year isn't the current one. Month: "June 2024". `.all`: no heading |
| `photoIDs` | `[PhotoID]` | Ordered as the folder's sort order |

**Rules**:
- Sections are ordered by date in the sort direction, and photos within a section keep the global
  sort order.
- Every photo is in exactly one section, so the flattened sections equal the sorted photos.
- Unreadable photos are grouped by their modification date, like any undated photo.
- With `fileName` sorting there is one `.all` section, with no header.

**Derived state (UI)**: a section's selection state is `.none`, `.some` or `.all` (data-model
`DateSection.photoIDs` ∩ `AppModel.selection`).

## LayoutResult (new; output of TimelineLayout)

| Field | Type | Notes |
|---|---|---|
| `itemFrames` | `[PhotoID: CGRect]` (and an ordered array) | Content coordinates |
| `headerFrames` | `[SectionID: CGRect]` | Unpinned position; pinning is applied at display time |
| `rows` | `[(minY, maxY, range)]` | Sorted, so visible items can be found by binary search |
| `contentHeight` | `CGFloat` | |
| `markers` | `[(label, kind, y)]` | Year and month markers for the scrubber |

**Inputs**: sections, aspect ratios (`pixelWidth / pixelHeight`; 1.0 for unreadable or unknown),
container width, and the zoom level's row height and gap. **Rules**: see
[contracts/timeline-layout.md](contracts/timeline-layout.md).

## TimelinePosition (new, runtime)

| Field | Type | Notes |
|---|---|---|
| `photoID` | `PhotoID` | The anchor photo |
| `offset` | `CGFloat` | Distance from the anchor's top to the top of the view (or to the pointer for a pinch) |

Recorded before a re-flow, re-sort or live update, and restored afterwards (research R4 and R8).
If the anchor photo is gone, the nearest surviving neighbor in the old order is used.

## SelectionAnchor (new, runtime)

| Field | Type | Notes |
|---|---|---|
| `AppModel.selectionAnchor` | `PhotoID?` | The last photo clicked or circle-toggled. ⇧-click selects from here to the clicked photo in flattened timeline order (FR-015). Cleared when the selection is cleared |
