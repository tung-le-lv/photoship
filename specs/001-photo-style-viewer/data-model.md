# Data Model: Photo Style Viewer

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md) | **Date**: 2026-11-28

Entities come from the spec's Key Entities. Field types are given in Swift terms because the plan
fixes the language. Persisted forms are defined in [contracts/app-data.md](contracts/app-data.md).

```text
AppSettings 1 ──< RecentFolder (≤ 10)
PhotoFolder 1 ──< Photo
Photo       1 ──o StyleAssignment (0..1) >── 1 Style
ExportJob   1 ──< ExportItem >── 1 Photo
```

---

## PhotoFolder

A folder the user has opened.

| Field | Type | Notes |
|---|---|---|
| `id` | `FolderID` (String) | SHA-256 hex of `volumeUUID + ":" + folderFileID`. Stable across folder renames and moves within a volume (R13) |
| `url` | `URL` | Resolved from the security-scoped bookmark |
| `displayName` | `String` | Last path component |
| `sortOrder` | `PhotoSortOrder` (named to avoid clashing with Foundation's `SortOrder`) | `.captureDateAscending` (default), `.captureDateDescending`, `.fileName` (FR-003) |
| `thumbnailSize` | `ThumbnailSize` | `.small` (128 pt), `.medium` (192 pt, default), `.large` (256 pt) (FR-004) |
| `photos` | `[Photo]` | Supported photos directly in the folder, in `sortOrder` |
| `availability` | `FolderAvailability` | See the state machine below |
| `lastOpenedAt` | `Date` | |

**Validation**
- The URL must be a directory the app can read. Otherwise availability becomes
  `.accessDenied` or `.missing`.
- `photos` never includes subfolders' contents, hidden files, or unsupported types (FR-001,
  FR-002).

**State: `FolderAvailability`**

```text
            open / bookmark resolved
  (none) ───────────────────────────► scanning ──scan done──► available
                                          │                     │  ▲
                              read error  │       volume gone /  │  │ volume back /
                                          ▼       folder deleted ▼  │ folder reappears
                                    accessDenied               missing
```

- In `missing`, the grid keeps the last known photos dimmed, with a banner, and all style
  assignments are kept. A rescan happens automatically when FSEvents reports the root again.
- In `accessDenied`, the app shows an explanation and a "Choose Folder Again" action, which
  renews the bookmark.

## Photo

One supported image file directly inside a PhotoFolder.

| Field | Type | Notes |
|---|---|---|
| `id` | `PhotoID` (String) | The file name, unique within the folder. The primary key for assignments |
| `fileID` | `UInt64` | The volume-unique file ID. Used to carry assignments across renames (R10) |
| `fileName` | `String` | |
| `format` | `PhotoFormat` | `.jpeg`, `.png`, `.heic`, `.tiff`, decided by UTType conformance, not by extension alone |
| `fileSize` | `Int64` | Part of the thumbnail cache key |
| `modifiedAt` | `Date` | Part of the cache key; the fallback for sorting |
| `captureDate` | `Date?` | EXIF `DateTimeOriginal`, then TIFF `DateTime`, otherwise nil |
| `sortDate` | `Date` | `captureDate ?? modifiedAt` (FR-003) |
| `pixelWidth`, `pixelHeight` | `Int` | After applying orientation |
| `orientation` | `CGImagePropertyOrientation` | Raw EXIF value |
| `colorSpaceName` | `String?` | For display in info and for tests |
| `cameraModel` | `String?` | TIFF `Model` (FR-006) |
| `loadState` | `PhotoLoadState` | See below |

**Validation**
- A file counts as a photo only if its UTType conforms to `public.jpeg`, `public.png`,
  `public.heic`, `public.heif`, or `public.tiff`, and its name doesn't start with `.`.
- Ties in sorting break by `fileName` (localized standard compare), so the order is total and
  stable.

**State: `PhotoLoadState`**

```text
pending ──metadata read──► ready ──thumbnail decoded──► thumbnailReady
   │                        │
   └──── header unreadable ─┴──── decode failed ─────► unreadable ("Can't open")
```

- `unreadable` photos stay in the grid as placeholder tiles, can't be styled, and are reported
  as skipped in export summaries (spec edge case).
- A file whose `fileSize` or `modifiedAt` changes on disk goes back to `pending`.

## Style

A named built-in look, loaded from JSON
([contracts/style-definition.schema.json](contracts/style-definition.schema.json)).

| Field | Type | Notes |
|---|---|---|
| `id` | `StyleID` (String) | Lowercase kebab-case, e.g. `soft-portrait`. Used in export file names |
| `name` | `String` | Display name, e.g. "Soft Portrait" |
| `description` | `String` | One line, shown in the panel (spec US2 scenario 1) |
| `sortIndex` | `Int` | Order in the style panel |
| `kind` | `StyleKind` | `.color` or `.monochrome` |
| `adjustments` | `ColorAdjustments` | Baked into the LUT (R6) |
| `effects` | `SpatialEffects` | Grain and vignette, applied after the LUT |
| `lut` | `Data` (runtime only) | 64³ RGBA float cube, built once per style at load time |

**Validation** (at catalog load; an invalid style file fails tests and is excluded at runtime with
a logged error)
- `id` is unique, matches `^[a-z0-9]+(-[a-z0-9]+)*$`, and is not `original`, which is reserved.
- Every numeric parameter is within the schema range.
- The tone curve has 5 points with strictly increasing x in [0, 1].
- `name` doesn't contain any reserved trademark term from the denylist in the test suite
  (Constitution style-naming rule).

**Original** is not a Style record. It means "no StyleAssignment".

## StyleAssignment

The link between a Photo and its chosen Style.

| Field | Type | Notes |
|---|---|---|
| `photoID` | `PhotoID` | |
| `styleID` | `StyleID` | Must exist in the catalog. Unknown IDs (for example, a style removed in a later version) are kept on disk but shown as "Original" with a warning badge |
| `strength` | `Int` | 0 to 100 inclusive, default 100 (FR-016) |
| `updatedAt` | `Date` | |

**Rules**
- There is at most one assignment per photo. Applying a style replaces the previous one.
- Choosing "Original" or "Remove style" deletes the assignment.
- Strength 0 is kept as an assignment, because the user chose it, but it renders exactly as the
  original (FR-016).
- Every change (apply, strength, remove, single or batch) is registered as one undoable action
  on the window's `UndoManager`. Undo restores the previous assignments exactly (FR-015).
- Persistence is debounced to 1 s and written atomically (R13). Assignments survive restarts
  (FR-014, US3 scenario 6).
- On rename (same `fileID`, new name), the assignment's `photoID` is rewritten. On deletion, the
  assignment is removed after the next successful scan.

## ExportSettings

The user's choices in the export sheet, persisted as the defaults for next time.

| Field | Type | Notes |
|---|---|---|
| `destination` | `URL` (via bookmark) | Last used destination (FR-021) |
| `jpegQuality` | `Int` | 50 to 100, default 90 (FR-022) |
| `removeLocation` | `Bool` | Default false (FR-024) |

## ExportJob

A request to write styled copies of selected photos.

| Field | Type | Notes |
|---|---|---|
| `id` | `UUID` | |
| `settings` | `ExportSettings` | Snapshot taken at start |
| `items` | `[ExportItem]` | Selected photos that have an assignment, in grid order. Selected photos with no assignment are listed as `skipped(.noStyle)` |
| `state` | `ExportJobState` | See below |
| `startedAt`, `finishedAt` | `Date?` | |
| `completedCount`, `totalCount` | `Int` | For the progress UI (FR-026) |

**State: `ExportJobState`**

```text
ready ──start──► running ──all items done──► completed
                  │   │
          cancel  │   └── destination unwritable / disk full ──► failed
                  ▼
              cancelling ──in-flight items finish or abort──► cancelled
```

- `completed`, `cancelled`, and `failed` are terminal states, and each shows the summary
  (FR-026).
- On `cancelled` and `failed`, finished files are kept and no temp files remain (FR-027).

## ExportItem

| Field | Type | Notes |
|---|---|---|
| `photoID` | `PhotoID` | |
| `assignment` | `StyleAssignment` | Snapshot, so edits made during the export don't affect it |
| `state` | `ExportItemState` | `queued → rendering → writing → exported(URL)`, or `failed(reason)`, or `skipped(reason)` |

**Reasons**: `noStyle`, `unreadableSource`, `sourceMissing`, `destinationUnwritable`, `diskFull`,
`cancelled`.

## AppSettings and RecentFolder

| Field | Type | Notes |
|---|---|---|
| `recentFolders` | `[RecentFolder]` | Most recent first, capped at 10 (FR-009) |
| `lastFolderID` | `FolderID?` | Reopened on launch (FR-009) |
| `exportDefaults` | `ExportSettings` | |

`RecentFolder`: `folderID`, `displayName`, `bookmark: Data` (security-scoped), `lastOpenedAt`.
A bookmark that no longer resolves is shown as unavailable in the Recent menu with an option to
remove it.

## Requirement coverage

| Requirement | Entity or field |
|---|---|
| FR-001, FR-002 | `PhotoFolder.photos`, Photo validation |
| FR-003 | `Photo.sortDate`, `PhotoFolder.sortOrder` |
| FR-004 | `PhotoFolder.thumbnailSize` |
| FR-006, FR-008 | `Photo.cameraModel`, `captureDate`, `pixelWidth/Height`, `orientation`, `colorSpaceName` |
| FR-009 | `AppSettings.recentFolders`, `lastFolderID` |
| FR-010 | `Photo.fileID`, rename rule in StyleAssignment |
| FR-011, FR-017 | `Style` |
| FR-014 to FR-016, FR-019 | `StyleAssignment` rules |
| FR-021 to FR-027 | `ExportSettings`, `ExportJob`, `ExportItem` |
| FR-030 | Every persisted entity lives in app data (see [contracts/app-data.md](contracts/app-data.md)) |
