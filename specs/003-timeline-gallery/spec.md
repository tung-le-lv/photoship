# Feature Specification: Timeline Gallery

**Feature Branch**: `003-timeline-gallery`

**Created**: 2026-11-28

**Status**: Draft

**Input**: User description: "I want the gallery view to follow google photo functionality"

## User Scenarios & Testing *(mandatory)*

The gallery (the thumbnail grid from feature 001) becomes a photo **timeline** that works the way
people know from popular photo-library apps such as Google Photos. Photos are shown uncropped in
tidy rows and grouped under dates, newest first. You can zoom the grid in and out and jump
through time with a scrubber. Selection works through check circles. This covers the gallery's
behavior only; Photoship keeps its own look and name.

### User Story 1 - Browse photos as a dated timeline (Priority: P1)

The user opens a folder and sees photos grouped by the day they were taken, newest first, under
date headings such as "Sat, 1 Jun 2024". Each photo appears whole, at its real shape (wide,
tall or square, never cropped to a square), packed into rows of equal height that fill the
window width edge to edge.

**Why this priority**: The dated, uncropped layout is what makes the gallery feel like a modern
photo library, and the other stories build on it.

**Independent Test**: Open a folder with photos from several days and of mixed shapes. Photos
appear under correct, newest-first day headings. No photo is cropped. Every full row fills the
width exactly, and resizing the window re-flows the rows.

**Acceptance Scenarios**:

1. **Given** a folder with photos taken on 3 different days, **When** it opens, **Then** the grid
   shows 3 day sections, newest day first. Each section has a heading with the weekday and date,
   and its photos are newest first.
2. **Given** a mix of landscape, portrait and square photos, **When** the grid shows them,
   **Then** each thumbnail shows the whole photo at its real proportions. Photos in a row share
   one height, and each row except a section's last row spans the full width.
3. **Given** the window is resized, **When** the width changes, **Then** rows re-flow to fill the new
   width, and the photo that was at the top of the view stays in view.
4. **Given** a day's last row has too few photos to fill the width, **When** it is shown,
   **Then** those photos keep the normal row height and are aligned left. They are not stretched.
5. **Given** a day with more photos than fit on screen, **When** the user scrolls through it,
   **Then** that day's heading stays pinned at the top of the grid until the next day's heading
   reaches it.

---

### User Story 2 - Zoom the grid and jump through time (Priority: P2)

The user zooms the grid out to see more of the timeline at once, down to dense overviews where
photos are grouped by month. They zoom back in for large thumbnails. A scrubber along the right
edge shows the years and months in the folder. Dragging it, or clicking a year or month on it,
jumps there.

**Why this priority**: Folders hold thousands of photos. Zooming and scrubbing make getting to
"last summer" a two-second task.

**Independent Test**: In a folder spanning several years, zoom out to the month overview, then
drag the scrubber to a month two years back. The grid lands there in one move. Zoom back in and
the same photos stay under the pointer.

**Acceptance Scenarios**:

1. **Given** the grid, **When** the user pinches out on the trackpad, presses ⌘= (zoom in) or ⌘−
   (zoom out), or uses the toolbar zoom controls, **Then** the grid steps through six zoom levels:
   **Large**, **Medium** (default), **Small** (grouped by day), then **Week**, **Month** and
   **Year** (denser, with week, month and year headings).
2. **Given** the user zooms with the pointer over a photo, **When** the zoom level changes,
   **Then** that photo stays under the pointer. When zooming from the keyboard, the photo at the
   top of the view stays in view.
3. **Given** a folder whose photos span more than one month, **When** the grid is shown,
   **Then** a scrubber on the right edge shows year labels spaced in proportion to how many photos
   each year has.
4. **Given** the scrubber, **When** the user hovers over it, **Then** a label shows the month and
   year at that point. **When** they drag or click, **Then** the grid scrolls to that point
   immediately.
5. **Given** the user relaunches, **When** the folder reopens, **Then** the zoom level they last
   used for that folder is restored.

---

### User Story 3 - Select photos with check circles (Priority: P3)

Hovering over a photo shows a check circle in its corner. Clicking the circle selects the photo
without opening it. Once anything is selected, a single click on any photo toggles its selection
instead of opening it. Hovering a date heading shows a circle that selects every photo from that
day or month. A selection bar replaces the toolbar title, showing the count and the actions for
the selection: apply a style, export, and clear.

**Why this priority**: It's the expected way to pick many photos in a timeline, and it makes
selecting a whole day for batch styling a single click. Feature 001's ⇧ and ⌘ click selection
still works, so this refines selection rather than enabling it.

**Independent Test**: Hover a photo and click its circle: it's selected and the viewer doesn't
open. Click two more photos: they toggle. Click a day heading's circle: the whole day is
selected. Press Esc: the selection clears and clicks open photos again.

**Acceptance Scenarios**:

1. **Given** nothing is selected, **When** the pointer is over a photo, **Then** a check circle
   appears in its top-left corner. Clicking the circle selects the photo; clicking elsewhere on the
   photo opens it in the viewer.
2. **Given** at least one photo is selected, **When** the user clicks a photo, **Then** its
   selection toggles and the viewer doesn't open. Every photo shows its circle (filled for
   selected, empty for unselected).
3. **Given** at least one photo is selected, **When** the user ⇧-clicks another photo, **Then**
   every photo between the last-clicked photo and this one becomes selected, across date sections.
4. **Given** a date heading, **When** the user clicks its circle, **Then** all photos in that
   section are selected. If they were all already selected, they are all deselected.
5. **Given** a selection, **When** it is not empty, **Then** a selection bar shows "*N* selected",
   with buttons for Styles (opens the style panel for the selection), Export, and Clear (✕).
   Esc or Clear empties the selection.
6. **Given** a selection made with check circles, **When** the user applies a style or exports,
   **Then** it behaves exactly as feature 001's batch actions.

---

### Edge Cases

- **Photos without a capture date**: they are grouped by their file modification date, as feature
  001 already sorts them. They are not put in a separate "unknown date" group.
- **Very wide or very tall photos** (panoramas): a thumbnail's shape is kept between 4:1 (at most
  4 times wider than tall) and 1:2.5 (at most 2.5 times taller than wide). Only photos beyond
  those limits are cropped, from the center, to the limit, so a single panorama can't become a
  one-photo row.
- **Unreadable files**: they occupy a square "Can't open" tile in their date section (by
  modification date).
- **File name sort**: when the user picks File Name ordering (feature 001), the grid shows one
  uncropped, justified flow without date headings, and the scrubber shows letters instead of
  dates.
- **Files added while the folder is open**: a new photo appears in its correct day section without
  moving the photos currently in view (if the insertion is above the view, the scroll position
  compensates).
- **Day boundaries**: a photo belongs to the day of its local capture time (the time shown in its
  info), not the viewer's current time zone.
- **A single huge day** (for example 2,000 photos from one event): it scrolls as smoothly as
  any other part of the grid. The heading stays pinned while you scroll through that day.
- **Small windows**: at the minimum window width, every zoom level still shows at least 2 photos
  per row on average.
- **Folder unavailable**: the dimmed grid keeps its sections and scrubber (feature 001 behavior).

## Requirements *(mandatory)*

### Functional Requirements

**Timeline layout**

- **FR-001**: The gallery MUST group photos into date sections, by day at the Large, Medium and
  Small zoom levels and by month at the Month level, using each photo's capture date (or
  modification date when it has none).
- **FR-002**: Sections and the photos within them MUST be ordered newest first by default.
  Oldest first MUST remain available through View ▸ Sort By, and reverses both the section order
  and the order within each section.
- **FR-003**: Each section MUST have a heading. At day level it shows the weekday and date
  ("Sat, 1 Jun 2024"), plus the year when it isn't the current year. At month level it shows
  "June 2024". It also shows a place for the selection circle (FR-014).
- **FR-004**: Thumbnails MUST show the whole photo at its real proportions, within the panorama
  limits in Edge Cases. Photos MUST be laid out in rows of equal height that exactly fill the
  available width. A section's last row keeps the target height and is left-aligned.
- **FR-005**: The layout MUST re-flow when the window or panel width changes, keeping the photo
  at the top of the view in view.
- **FR-006**: The heading of the section at the top of the view MUST stay pinned while scrolling
  through it.
- **FR-007**: With File Name sorting, the grid MUST show a single justified flow without date
  headings.

**Zoom and scrubber**

- **FR-008**: The gallery MUST offer six zoom levels: Large, Medium (default), Small, Week, Month
  and Year. Each successive level shows smaller thumbnails. The first three group by day; Week,
  Month and Year group by week, month and year. (Week and Year were added after implementation.)
- **FR-009**: Users MUST be able to change the zoom level by trackpad pinch, ⌘= and ⌘−, and a
  zoom control in the toolbar. Feature 001's ⌘1 to ⌘3 thumbnail sizes map to Large, Medium and
  Small, and ⌘4, ⌘5 and ⌘6 select Week, Month and Year.
- **FR-010**: Changing the zoom level MUST keep the photo under the pointer in place when zooming
  by trackpad, and otherwise keep the photo at the top of the view in view.
- **FR-011**: The zoom level MUST be remembered per folder, replacing feature 001's per-folder
  thumbnail size.
- **FR-012**: When a folder's photos span more than one month, the gallery MUST show a scrubber
  along its right edge with year labels positioned in proportion to photo counts. Hovering shows
  the month and year at the pointer. Clicking or dragging scrolls the grid to that point
  immediately.

**Selection**

- **FR-013**: Hovering a photo MUST show a check circle. Clicking the circle MUST toggle that
  photo's selection without opening the viewer.
- **FR-014**: Hovering a section heading MUST show a check circle that selects all photos in the
  section, or deselects them if all are already selected.
- **FR-015**: While the selection is not empty, a single click on a photo MUST toggle its
  selection instead of opening it, and every photo MUST show its circle state. ⇧-click MUST
  select the range from the last clicked photo, across sections.
- **FR-016**: While the selection is not empty, a selection bar MUST show the count and offer
  Styles, Export and Clear. Esc and Clear empty the selection.
- **FR-017**: Feature 001's ⇧-click, ⌘-click, rubber-band, ⌘A and keyboard selection MUST keep
  working, and all selection methods MUST share one selection.

**Compatibility**

- **FR-018**: Everything feature 001 and 002 do from the grid MUST keep working in the timeline:
  - opening the viewer, and returning to the same photo;
  - style chips and styled thumbnails;
  - "Can't open" tiles;
  - live folder updates;
  - batch styling;
  - export.
- **FR-019**: Arrow keys in the viewer MUST step through photos in timeline order, newest first
  by default.

### Key Entities *(include if feature involves data)*

- **Date Section**: A group of photos sharing a day (or a month at the Month level). It has a
  date, a heading label, its photos in order, and a selection state (none, some or all).
- **Zoom Level**: One of Large, Medium, Small, Week, Month or Year. Remembered per folder.
- **Timeline Position**: Which photo or date is at the top of the view. Used to keep the user's
  place across re-flows, zoom changes and live updates, and to drive the scrubber.
- **Selection**: As in feature 001, plus the "last clicked" anchor for ⇧-click ranges.

## Success Criteria *(mandatory)*

### Measurable Outcomes

These are measured on the reference computer (an Apple Silicon Mac with 8 GB of memory) with the
1,000-photo test folder and a 10,000-photo folder, as in feature 001.

- **SC-001**: The first screen of the timeline appears within 1 second of choosing a folder, the
  same budget as feature 001.
- **SC-002**: Scrolling the timeline of 10,000 photos stays smooth (60 frames per second), with
  no blank thumbnails visible for more than 0.2 seconds.
- **SC-003**: Changing the zoom level, or resizing the window, re-flows the visible timeline
  within 0.2 seconds while keeping the same photo in view.
- **SC-004**: Jumping with the scrubber to any month shows that month's photos within 0.3 seconds.
- **SC-005**: No thumbnail at the Large, Medium or Small zoom levels crops the photo, apart from
  panoramas beyond the shape limits.
- **SC-006**: In a test with 5 users, each selects every photo from a given day and exports them
  in under 15 seconds, without help.
- **SC-007**: In a test with 5 users, each finds a photo from a named month two years back in
  under 10 seconds, using zoom or the scrubber.
- **SC-008**: All feature 001 and 002 acceptance scenarios that start from the grid still pass.

## Assumptions

- **Scope** is the gallery's layout, navigation and selection behavior, modeled on Google Photos'
  photo grid. Other Google Photos features are **out of scope**: albums, search by content,
  faces, places and map, memories, sharing, favorites/archive/trash, editing tools, and cloud
  sync. Photoship stays a local, offline folder viewer (Constitution I) and never deletes or
  moves photos (Constitution II).
- **Look**: only the behavior follows familiar photo-library conventions. Photoship keeps its own
  name, styling and icons, with no copied branding.
- **Default order**: newest first becomes the default for folders without a saved preference.
  Folders that already have a saved sort order keep it.
- **Thumbnail sizes**: feature 001's Small, Medium and Large thumbnail sizes become zoom levels
  (FR-009), and a saved size migrates to the matching level.
- **Viewer**: the full-screen viewer, style panel and export are unchanged, apart from following
  the timeline order.
- **Subfolders**: photos still come only from the chosen folder, not subfolders (feature 001).
