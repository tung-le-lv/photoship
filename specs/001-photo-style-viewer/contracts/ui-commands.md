# Contract: UI Commands, Shortcuts, and Selection

The user-facing command surface. Acceptance scenarios in [spec.md](../spec.md) and the manual
checks in [quickstart.md](../quickstart.md) are run against this table.

## Menu commands

> **View ▸ Thumbnail Size superseded by feature 003**: replaced by Zoom In (⌘=), Zoom Out (⌘−)
> and View ▸ Zoom ▸ Large, Medium, Small, Month (⌘1 to ⌘4). Grid clicks and selection are extended
> by check circles. See [003 ui-commands-delta.md](../../003-timeline-gallery/contracts/ui-commands-delta.md).
>
> **Style menu superseded by feature 002**: the Style rows below were replaced by genre submenus
> and a Favorites submenu (⌃1…⌃9 on the first nine favorites). See
> [002 ui-commands-delta.md](../../002-genre-style-library/contracts/ui-commands-delta.md).

| Menu | Command | Shortcut | Enabled when | Requirement |
|---|---|---|---|---|
| File | Open Folder… | ⌘O | Always | FR-001 |
| File | Open Recent ▸ (10 items, Clear Menu) | — | Recent folders exist | FR-009 |
| File | Export Selected… | ⌘E | At least 1 selected photo has a style | FR-021 |
| Edit | Undo / Redo (style change) | ⌘Z / ⇧⌘Z | Undo stack not empty | FR-015 |
| Edit | Select All | ⌘A | Grid focused | FR-018 |
| Edit | Deselect All | ⇧⌘A | Selection not empty | FR-018 |
| View | Sort By ▸ Capture Date (Oldest First), Capture Date (Newest First), File Name | — | Folder open | FR-003 |
| View | Thumbnail Size ▸ Small, Medium, Large | ⌘1 / ⌘2 / ⌘3 | Folder open | FR-004 |
| View | Show Style Panel | ⌥⌘S | Viewer open, or grid with a selection | US2 |
| View | Actual Size / Zoom to Fit | ⌘0 / ⌘9 | Viewer open | FR-005 |
| Style | Clear Style (remove style; was "Original") | ⌘⌫ | Selection or viewed photo has a style | FR-019 |
| Style | *Style name* (one item per built-in style, in `sortIndex` order) | ⌃1 … ⌃8 | Selection or viewed photo exists | FR-011, FR-019 |
| Style | Stronger / Weaker (±10 strength) | ⌘] / ⌘[ | Target has a style | FR-016 |

## Keyboard in the grid and viewer

| Key | Grid | Viewer |
|---|---|---|
| ← → ↑ ↓ | Move focus. With ⇧, extend the selection | ← → previous or next photo in grid order (FR-007) |
| Return or Space | Open the focused photo in the viewer | — |
| Esc | Clear the selection | Return to the grid, with this photo focused and scrolled into view (US1 scenario 4) |
| `\` (hold) | — | Show the original while held (FR-013) |

## Mouse selection in the grid (FR-018)

| Action | Result |
|---|---|
| Click | Select only that photo |
| ⇧-click | Select the range from the anchor to the clicked photo |
| ⌘-click | Toggle that photo, leaving the rest of the selection unchanged |
| Double-click | Open the photo in the viewer |
| Drag on empty space | Rubber-band select |

The toolbar shows "*N* selected" whenever the selection is not empty.

## Style panel

- Lists Original, then each style by `sortIndex`. Each row shows the name, the one-line
  description, and a mini-preview of the current photo (rendered from its thumbnail).
- The active style is checked. With a mixed selection in the grid, the panel shows "Multiple".
- The strength slider runs from 0 to 100 in steps of 1 and appears only when a style is active.
  The preview updates while dragging, and one undo entry is recorded per drag (FR-016,
  US4 scenario 1).
- A "Hold to compare" button behaves like the `\` key.

## Grid tile badges

| Badge | Meaning |
|---|---|
| Style name chip (bottom left) | The photo has a StyleAssignment (FR-020) |
| "Can't open" placeholder | `PhotoLoadState.unreadable` |
| ⚠︎ on the chip | The assignment refers to an unknown style ID |

## Export sheet (FR-021 to FR-024)

- **Destination**: shows the last-used folder, with a "Choose…" button.
- **Quality**: no setting. The sheet states "Full resolution, maximum quality": each photo keeps
  its own format, colors and bit depth (contracts/export-output.md). The JPEG quality slider was
  removed after implementation so exports can never lose quality.
- **Remove location**: checkbox labeled "Remove location (GPS) from exported photos".
- **Summary line**: "Export *N* photos" plus "*M* selected photos have no style and will be skipped".
- **Progress view**: "*k* of *N*", a progress bar, and a Cancel button (FR-026). Browsing remains
  possible while it runs.
- **Summary**: when the export ends, a summary card appears over the window. It is non-modal, so it
  never blocks browsing or quitting, and it closes with Done.
