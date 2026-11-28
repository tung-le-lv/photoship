# Contract: UI Changes for the Timeline Gallery

Changes to [feature 001's UI contract](../../001-photo-style-viewer/contracts/ui-commands.md) and
[feature 002's delta](../../002-genre-style-library/contracts/ui-commands-delta.md). Anything not
mentioned here is unchanged.

## View menu

| Item | Shortcut | Notes |
|---|---|---|
| Zoom In | ⌘= | One level larger; disabled at Large |
| Zoom Out | ⌘− | One level smaller; disabled at Year |
| Zoom ▸ Large / Medium / Small | ⌘1 / ⌘2 / ⌘3 | Grouped by day. Replaces 001's Thumbnail Size ▸ Small / Medium / Large (FR-009) |
| Zoom ▸ Week / Month / Year | ⌘4 / ⌘5 / ⌘6 | Grouped by week, month or year (Week and Year added after implementation) |
| Sort By ▸ … | — | Unchanged items; the default for new folders is now Capture Date (Newest First) |

The viewer's Actual Size (⌘0) and Zoom to Fit (⌘9) are unchanged.

## Toolbar

- **Size** (three grid icons): Large, Medium, Small. Picking one groups by day.
- **Group by** (Day | Week | Month | Year): Day returns to the last day size used.
- **Date headings** sit directly on the grid, with no bar behind them. Only the heading pinned at
  the top while scrolling gets a blurred backdrop, so it stays readable over the photos.
- **Sort menu** (↑↓ icon): Date (Newest First), the default; Date (Oldest First); File Name. This
  is the same setting as View ▸ Sort By. Shown while the grid is visible.

- **Zoom control:** a segmented control with four icons for the zoom levels, shown while the grid
  is visible.
- **Selection bar:** while the selection isn't empty, a bar across the top of the grid shows ✕
  (Clear), "*N* selected", **Styles** (opens the style panel for the selection) and **Export…**
  (same as ⌘E).

## Grid interaction

| Action | Nothing selected | Something selected |
|---|---|---|
| Hover a photo | Its check circle appears (top-left) | All circles are visible already |
| Click a photo's circle | Selects it; the viewer doesn't open | Toggles it |
| Click a photo | Opens the viewer | Toggles its selection |
| ⇧-click a photo | Native range (001) | Selects the range from the anchor, across sections |
| ⌘-click, rubber band, ⌘A, ⇧-arrows | As in 001 | As in 001 |
| Double-click | Opens the **style grid window** for the photo (added after 003; see below) | Toggles (no window) |
| Return / Space | Opens the viewer | Opens the viewer |
| Hover a section heading | Its circle appears | Its circle shows empty, partial or filled |
| Click a heading's circle | Selects the section | Selects all of it, or deselects all when all are selected |
| Esc | — | Clears the selection |
| Pinch | Steps the zoom level, keeping the photo under the pointer in place | Same |

## Style grid window (added after feature 003)

- **Opening it:** double-click a photo in the timeline (when nothing is selected), or use Style ▸
  Try All Styles… (⇧⌘T) on the viewed photo or a single selected photo. Because double-click is
  now distinct, a single click opens the viewer after the system double-click interval.
- **Contents:** one window per photo, titled "Styles — *file name*", with the compact title bar
  like the main window. The **original is pinned in a right pane** for comparison (drag the divider
  to resize it). The left pane shows every style, grouped by genre, each rendered through the
  same pipeline as preview and export.
- **Title bar:** double-clicking anywhere on the title bar except buttons, including on the title
  text, follows the system setting (fill/zoom or restore, minimize, or nothing), in both windows.
- **Selecting:** click tiles to select styles. There's a tile-size control and Select All.
- **Full size:** double-click a tile (or choose View Full Size from its menu) to see that style as
  large as the window allows, rendered from a 2560 px source. The bar along its top has ‹ › (also
  ← →) to step through the section the tile came from, wrapping at the ends; **Original**, which
  shows the original while held down (or hold Space); Select; Apply to Photo; and **Close** (also
  Esc, or double-click the photo).
- **Apply to Photo:** with exactly one style selected, applies it to the photo in the library (one
  undo step).
- **Export…:** writes one full-resolution JPEG per selected style to a folder you choose, using
  the saved export settings (quality, remove location). Files are named `<base>-<styleID>.jpg`
  and never overwrite (001 export contract). Progress and the result show at the bottom of the
  window.

## Scrubber

- **Position:** on the right edge of the grid, 40 pt wide. (This was 16 pt in the first draft; it
  was widened at implementation so that year labels such as "2024" fit in the gutter instead of
  covering photos.)
- **When shown:** only when the photos span more than one month. It is semi-transparent until
  hovered.
- **Markers:** year labels; at the Month level, month ticks as well.
- **Hover:** shows a bubble with "June 2024" for that position.
- **Click or drag:** jumps immediately.
- **File Name sort:** the markers are first letters instead.

## Accessibility

- **Check circles:** labeled "Select *file name*" or "Deselect *file name*".
- **Heading circles:** labeled "Select all photos from *date*".
- **Scrubber:** an adjustable element whose value is the month and year; increment and decrement
  move by one month.
