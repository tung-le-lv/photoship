# Feature Specification: Photo Style Viewer

**Feature Branch**: `001-photo-style-viewer`

**Created**: 2026-11-28

**Status**: Draft

**Input**: User description: "I want to create an application that read photos from a folder, view them. I can select photos to apply photo style such as vivid, nolstagic, etc. This is similar to fujifilm color set. You made the best choice for what type of application it should be such as web or desktop, etc"

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Browse and view photos from a folder (Priority: P1)

The user opens Photoship, chooses a folder on their computer, and sees every photo in it as a grid
of thumbnails. They open any photo to see it large, step to the next or previous photo, and go back
to the grid.

**Why this priority**: Nothing else works without it. It is also useful by itself as a fast,
offline photo viewer.

**Independent Test**: Choose a folder containing a mix of photos and non-photo files. Confirm that
every supported photo appears in the grid, opens in the viewer, and that the user can move through
all of them with the keyboard.

**Acceptance Scenarios**:

1. **Given** the app is open with no folder chosen, **When** the user chooses a folder containing
   200 photos, **Then** a grid of thumbnails appears showing those photos, sorted by capture date
   (oldest first), and files that are not supported photos are not shown.
2. **Given** the grid is showing, **When** the user opens a photo, **Then** it is shown as large as
   the window allows, with the correct orientation, and its file name, capture date, and
   dimensions are visible.
3. **Given** a photo is open in the viewer, **When** the user presses the right or left arrow key,
   **Then** the next or previous photo in the grid order is shown.
4. **Given** a photo is open in the viewer, **When** the user presses Escape, **Then** the grid
   returns with that photo scrolled into view and highlighted.
5. **Given** the user has opened a folder before, **When** they relaunch the app, **Then** the last
   folder opens automatically, and a list of recent folders is available.
6. **Given** the grid is showing, **When** the user changes the sort order to file name or capture
   date (newest first), **Then** the grid reorders immediately.

---

### User Story 2 - Preview styles on a photo (Priority: P2)

While viewing a photo, the user opens a panel of styles (for example Vivid or Nostalgic). Choosing
a style shows the photo with that look right away. They can try styles one after another, compare
the result with the original, and go back to the original at any time. The original file is never
changed.

**Why this priority**: Trying film-like looks is the core creative value of the product. It builds
on the viewer from Story 1.

**Independent Test**: Open one photo, choose each built-in style in turn, and confirm that the
preview changes each time, that the compare action shows the original, and that the photo file on
disk is byte-for-byte unchanged afterwards.

**Acceptance Scenarios**:

1. **Given** a photo is open in the viewer, **When** the user opens the style panel, **Then** every
   built-in style is listed with its name, a one-line description, and a small preview of the
   current photo in that style.
2. **Given** the style panel is open, **When** the user chooses "Vivid", **Then** the photo is shown
   in the Vivid look without a noticeable wait.
3. **Given** a style is shown, **When** the user presses and holds the compare control (or its
   keyboard shortcut), **Then** the original is shown for as long as it is held, and the style
   returns when it is released.
4. **Given** a style is shown, **When** the user chooses "Original", **Then** the photo returns to
   its unstyled look.
5. **Given** the user has changed styles several times, **When** they use undo, **Then** each
   previous choice is restored in reverse order.
6. **Given** a style was chosen for a photo, **When** the user moves to another photo and comes
   back, **Then** the chosen style is still shown.

---

### User Story 3 - Apply a style to selected photos and export them (Priority: P3)

In the grid, the user selects several photos, applies one style to all of them, sees the
thumbnails update, and exports them. Exporting creates new styled image files in a folder the user
chooses, leaving the originals untouched.

**Why this priority**: Batch styling turns the app from a toy into a tool. Exporting gives the user
files they can share. It depends on the styles from Story 2.

**Independent Test**: Select 20 photos, apply "Nostalgic", export them to an empty folder, and
confirm that 20 new styled files appear with sensible names and the source photos' metadata, while
the source folder is unchanged.

**Acceptance Scenarios**:

1. **Given** the grid is showing, **When** the user clicks, Shift-clicks, Command-clicks, or uses
   Select All, **Then** the selection follows the standard desktop conventions for those actions,
   and the number of selected photos is shown.
2. **Given** 20 photos are selected, **When** the user applies "Nostalgic", **Then** all 20
   thumbnails update to show the style and each is marked with the style's name.
3. **Given** photos with styles applied are selected, **When** the user chooses Export and picks a
   destination folder, **Then** one new styled file per photo is written there, with progress shown
   (photos done and photos remaining).
4. **Given** an export is running, **When** the user cancels it, **Then** it stops after the current
   photo, files already finished are kept, and no partial files are left behind.
5. **Given** the destination already contains a file with the same name as an exported photo,
   **When** the export reaches it, **Then** the existing file is not overwritten and the new file is
   given a unique name.
6. **Given** the user applied styles to photos in a folder and closed the app without exporting,
   **When** they reopen that folder, **Then** those style choices are still applied.
7. **Given** selected photos have styles applied, **When** the user chooses "Remove style",
   **Then** those photos return to the original look.

---

### User Story 4 - Adjust a style's strength (Priority: P4)

After choosing a style, the user can make it stronger or weaker with a strength control, so that a
look like Vivid can be subtle on one photo and bold on another.

**Why this priority**: It refines results but is not needed to get value from the styles.

**Independent Test**: Apply "Vivid" to a photo, move the strength from 0 to 100, and confirm that
0 looks identical to the original, 100 is the full style, and the setting is kept and used in the
export.

**Acceptance Scenarios**:

1. **Given** a style is applied to a photo, **When** the user moves the strength control, **Then**
   the preview updates continuously while it moves.
2. **Given** strength is set to 0, **When** the user compares with the original, **Then** there is no
   visible difference.
3. **Given** a strength other than the default is set, **When** the photo is exported, **Then** the
   exported file uses that strength.
4. **Given** several photos are selected, **When** the user changes the strength, **Then** the
   change applies to every selected photo.

---

### Edge Cases

- **Empty folder, or no supported photos**: the grid shows an empty state explaining which file
  types are supported, and offers to choose another folder.
- **Unreadable or corrupt file**: it is shown in the grid as a placeholder tile marked "Can't
  open", is skipped during export with a note in the export summary, and does not stop the rest of
  the folder from loading.
- **Very large folder (10,000 or more photos)**: the grid appears and scrolls at the same speed as
  for small folders, with thumbnails filling in progressively.
- **Very large photo (100 megapixels or more)**: it opens and previews styles. It may take longer
  than usual, but the app stays responsive and shows that it is working.
- **Files added, removed, or renamed while the folder is open**: the grid updates to match within
  5 seconds, without the user reopening the folder.
- **Folder becomes unavailable** (external drive unplugged, network share drops): the app shows a
  clear message, keeps the user's style choices, and recovers when the folder comes back.
- **No permission to read the folder**: the app explains that access was denied and how to grant
  it.
- **Destination folder is the source folder**: allowed, because exports never overwrite. Exported
  files get distinct names.
- **Destination becomes full or unwritable during export**: the export stops, reports which photos
  were and were not exported, and leaves no partial files.
- **Photo is rotated by camera orientation metadata**: it is displayed and exported the right way up.
- **Photo uses a wide-gamut color profile** (for example Display P3 from a phone): its colors look
  correct in the viewer and in the export.
- **Monochrome style on an already black-and-white photo**: the style applies normally with no
  error.
- **Subfolders**: photos in subfolders of the chosen folder are not shown in this version.

## Requirements *(mandatory)*

### Functional Requirements

**Folder and browsing**

- **FR-001**: The system MUST let the user choose any folder on their computer and MUST show every
  supported photo directly inside it (not in subfolders) as a thumbnail grid.
- **FR-002**: The system MUST support photos in JPEG, PNG, HEIC/HEIF, and TIFF formats, and MUST
  ignore all other files in the folder.
- **FR-003**: The system MUST sort the grid by capture date, oldest first, by default. It MUST
  offer capture date (newest first) and file name as alternatives. Photos without a capture date
  MUST use the file's modification date.
- **FR-004**: The system MUST let the user change thumbnail size in the grid between at least three
  sizes.
- **FR-005**: The system MUST open a photo in a viewer that fits it to the window, and MUST let the
  user zoom to actual pixel size and pan.
- **FR-006**: The system MUST show the photo's file name, capture date, pixel dimensions, and
  camera model (when available) in the viewer.
- **FR-007**: The system MUST support keyboard navigation: arrow keys move between photos, Enter
  or Space opens the selected photo, and Escape returns to the grid.
- **FR-008**: The system MUST respect each photo's orientation metadata and embedded color profile
  when displaying it.
- **FR-009**: The system MUST reopen the most recently used folder on launch and MUST keep a list
  of at least 10 recent folders.
- **FR-010**: The system MUST reflect files added, removed, or renamed in the open folder without
  the user reopening it, within 5 seconds of the change.

**Styles**

- **FR-011**: The system MUST provide at least these built-in styles. Each has an original name and
  look, and none copies a camera manufacturer's film simulation names or recipes:

  | Style | Intended look |
  |---|---|
  | Original | No change; the photo as captured |
  | Vivid | High saturation and contrast; punchy, bright colors |
  | Nostalgic | Warm, slightly faded colors with soft highlights; feels like an old print |
  | Natural | Gentle, accurate color with slightly lifted shadows |
  | Soft Portrait | Low contrast, flattering skin tones, muted backgrounds |
  | Cool Matte | Cool tint, lifted blacks, reduced saturation |
  | Golden Hour | Warm amber tones and boosted warm colors |
  | Monochrome | Black and white with rich midtones |
  | Sepia | Warm brown toned black and white |

- **FR-012**: The system MUST show the selected style on the viewed photo as a preview, and
  previews MUST match the exported result in color and tone, differing only in resolution.
- **FR-013**: The system MUST let the user compare a styled photo with its original by pressing and
  holding a control or keyboard shortcut.
- **FR-014**: The system MUST remember the style chosen for each photo while the user moves between
  photos, and across app restarts, until the user removes it.
- **FR-015**: The system MUST let the user undo and redo style changes, including changes applied
  to multiple photos at once.
- **FR-016**: The system MUST provide a strength control from 0 to 100 for the applied style.
  Default is 100, and 0 MUST be visually identical to Original.
- **FR-017**: Applying the same style at the same strength to the same photo MUST always produce
  the same result.

**Selection and batch styling**

- **FR-018**: The system MUST support selecting multiple photos in the grid with click,
  Shift-click (range), Command-click (toggle), and Select All, and MUST show the selection count.
- **FR-019**: The system MUST let the user apply a style, change its strength, or remove the style
  for all selected photos in one action.
- **FR-020**: The system MUST show applied styles in grid thumbnails and mark each styled photo
  with its style's name.

**Export**

- **FR-021**: The system MUST export selected photos that have a style applied as new image files
  in a destination folder chosen by the user. It MUST remember the last destination.
- **FR-022**: Exports MUST be full resolution JPEG files at high quality by default. The user MUST
  be able to choose the quality level.
- **FR-023**: Exported file names MUST be the original name followed by the style name (for
  example `IMG_0042-nostalgic.jpg`). If that name already exists, a number MUST be added so that
  no existing file is ever overwritten.
- **FR-024**: Exports MUST keep the original's capture metadata (date, camera, exposure settings).
  They MUST also keep location data by default, with a clearly labeled option to remove it.
- **FR-025**: Exports MUST embed a standard color profile so that colors appear the same in other
  apps.
- **FR-026**: The system MUST show export progress, MUST let the user cancel, and MUST show a
  summary when finished. The summary lists how many photos were exported, which failed and why,
  and offers to reveal the destination folder.
- **FR-027**: A cancelled or failed export MUST NOT leave partially written files.

**Safety and privacy**

- **FR-028**: The system MUST NOT modify, move, rename, or delete any file in the user's photo
  folders. The only files it ever writes are new export files.
- **FR-029**: All features MUST work without an internet connection, and the system MUST NOT send
  photos or photo information off the user's computer.
- **FR-030**: The system MUST keep its own data (thumbnails, style choices, settings) outside the
  user's photo folders.

### Key Entities *(include if feature involves data)*

- **Photo Folder**: A folder on the user's computer that they have opened. It has a location, a
  last opened time, and a sort preference, and it contains Photos.
- **Photo**: One supported image file in a Photo Folder. It has a file name, format, pixel
  dimensions, capture date, orientation, color profile, and camera details when available. It may
  have one Style Assignment.
- **Style**: A named, built-in look (for example Vivid). It has a name, a one-line description, and
  the adjustments that define its look.
- **Style Assignment**: The link between a Photo and the Style chosen for it, plus the strength
  (0 to 100). It persists until it is removed and never changes the Photo's file.
- **Export Job**: A request to write styled copies of a set of Photos. It has a destination folder,
  a quality level, a location data option, progress, and a result for each photo (exported, failed
  with reason, or skipped).

## Success Criteria *(mandatory)*

### Measurable Outcomes

These times are measured on the project's reference computer (an Apple Silicon Mac with 8 GB of
memory), using a folder of 1,000 photos at 24 megapixels each.

- **SC-001**: After choosing a folder, the user sees the first screen of thumbnails within
  1 second. A folder opened before shows within 0.3 seconds.
- **SC-002**: Scrolling through the grid of 1,000 photos is smooth, with no blank thumbnails visible
  for more than 0.2 seconds.
- **SC-003**: Opening a photo from the grid shows it within 0.2 seconds.
- **SC-004**: Switching between styles on the viewed photo updates the preview within 0.15 seconds.
- **SC-005**: Exporting one styled 24 megapixel photo takes 2 seconds or less, and exporting 100
  of them takes under 60 seconds, during which the user can keep browsing.
- **SC-006**: In a test with 5 first-time users, all 5 can open a folder, apply a style to three
  photos, and export them in under 2 minutes without help.
- **SC-007**: After any sequence of viewing, styling, and exporting, every file in the source
  folder is byte-for-byte identical to how it was before.
- **SC-008**: A side-by-side check of preview and export at the same size shows no visible
  difference in color or tone for every built-in style.
- **SC-009**: With the network turned off, every acceptance scenario above passes.
- **SC-010**: Files added, removed, or renamed in the open folder appear in the grid within
  5 seconds.

## Assumptions

- **Platform**: Photoship is a desktop application for macOS on Apple Silicon. This was chosen over
  a web app because it reads folders on the user's computer directly, works offline, and can
  process large photos quickly (see the project constitution). Windows and Linux are not required
  for this version.
- **Single user**: one person uses the app on their own computer. There are no accounts, sharing,
  or sync.
- **Formats**: camera RAW files, video, and Live Photos are out of scope for this version.
- **Folder scope**: only photos directly inside the chosen folder are shown. Browsing subfolders
  and combining several folders into one library are out of scope.
- **Editing scope**: the app applies preset styles with a strength control only. Cropping,
  rotating, manual exposure or color adjustments, and creating or importing custom styles are out
  of scope.
- **Organizing**: the app does not delete, rate, tag, or move photos.
- **Export format**: exports are JPEG only in this version. Matching the source format is out of
  scope.
- **Styles**: the built-in style list in FR-011 is the starting set. Exact looks are tuned during
  design using reference photos. Names and recipes are original, as the constitution requires.
