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

## Clearing a style

Removing a photo's style (back to the original) is one undoable action, offered in four places:
- **Style ▸ Clear Style** (⌘⌫), renamed from "Original", for the viewed photo or the selection;
- **Clear Style** in the selection bar, shown when any selected photo has a style; it clears only
  those photos;
- **Right-click (or Control-click) a photo ▸ Clear Style**. Right-clicking a selected photo acts on
  the whole selection ("Clear Style from N Photos"); right-clicking any other photo selects it
  first. The same menu has Open, Try All Styles… and Export…;
- **Clear Style** under the style in the viewer's Info panel.

## Move to Trash

Moves photos to the macOS Trash (Constitution II, amended in 1.1.0 for this). Never a permanent
delete. Offered as:
- the **Delete key** (⌫ or ⌦): on the grid selection, or on the photo open in the viewer;
- **File ▸ Move to Trash…** (no shortcut, so it can't fire while typing in a search field; ⌘⌫ stays
  Clear Style);
- **right-click ▸ Move to Trash…** (right-clicking an unselected photo selects it first);
- the **trash button** in the selection bar.

A dialog always confirms first ("Move “IMG_0042.jpg” to the Trash?" / "Move 3 photos to the
Trash?"); **Return** or a second **Delete** press confirms (Move to Trash is the default button;
a held key's repeats don't count), Esc cancels. The viewer also has a round **trash button** under
ⓘ, and it owns the Delete key, so Delete works even after clicking the photo (except while the
style panel is open, whose search field needs ⌫). A RAW+JPEG shot
goes with its RAW file ("Move “DSCF0001.JPG” and its RAW file to the Trash?"). In the grid, the
next photo becomes the selection, so Delete, Return, Delete, Return… walks down the timeline. In
the viewer the neighbouring photos are decoded ahead, so the next one shows instantly. A
read-only volume (an SD card with its lock switch down) gets its own message. The photos leave the grid at once. In the viewer, the next photo is shown (or the
previous one, or the grid when none is left). **Undo (⌘Z)** puts them back where they were, with
their styles; a photo whose name is now taken stays in the Trash and the user is told. Finder's
Put Back works too. Files that can't be moved (locked, no permission) are left alone and
reported.

## Camera RAW

RAW files (Fujifilm RAF, DNG, CR2/CR3, NEF, ARW, …) are supported. A RAW and a JPEG/HEIC/TIFF/PNG
with the same base name (case-insensitive) are **one photo**: the JPEG is shown and edited, and
the RAW is its companion, marked **RAW+J** on the tile, listed in the Info panel, and moved to
the Trash and back with it. A RAW with no partner is a photo of its own (**RAW** badge), shown from
the preview the camera embeds in it (full RAW decoding only for 1:1 zoom and export, which
writes TIFF).

## Photo viewer

- The photo shows on its own; the file-details bar along the bottom was removed.
- **‹ ›** round buttons on the photo's left and right edges (shown while the pointer is over the
  photo, hidden at the first and last photo) go to the previous and next photo, like ← →.
- Top-right: a round **✕** returns to the grid, like Esc and Back to Grid; **ⓘ** under it opens
  the **Info** panel (also View ▸ Show Info, ⌘I). While the panel is open ⓘ is hidden; the
  panel's own ✕ or ⌘I closes it.
- **Info panel** (320 pt, on the right): the capture date and time in the photo's own time zone
  with its GMT offset; the camera, with ƒ-number, shutter, focal length and ISO, and the lens; the
  file name with megapixels, dimensions, format and size; the style applied and its strength; the
  GPS coordinates with **Open in Maps**; and the folder with **Show in Finder**. Camera, lens and
  location are read from the file when the panel shows the photo. Nothing is sent anywhere; only
  Open in Maps, when clicked, hands the coordinates to the Maps app.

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
- **Search** (toolbar, ⌘F): filters as you type by style name, family name or description,
  ignoring case and accents (the style panel's StyleSearch). Results keep family order, each
  family heading shows its match count, and Favorites hide while searching. Select All / Deselect
  All act on the matches; ← → in the full-size view step through the matches; Return opens the
  first match full size; Esc or the ⓧ clears the search.
- **Full size:** double-click a tile (or choose View Full Size from its menu) to see that style as
  large as the window allows, rendered from a 2560 px source. A **compare slider** sits on the
  photo: the original shows left of the divider and the style right of it, labelled in the top
  corners; drag anywhere on the photo to move the divider, which keeps its place between styles.
  The bar along the top has ‹ › (also ← →) to step through the section the tile came from,
  wrapping at the ends; Select; Apply to Photo; and a round **✕** (also Esc).
- **Group headings** (Favorites and each style family) are plain titles with no bar behind them,
  and scroll with their section. The same goes for the style panel's headings.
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
