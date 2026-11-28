# Contract: App Data on Disk

Every file Photoship writes outside an export destination. Implements FR-009, FR-014, FR-030, and
Constitution I and II. `<bundle-id>` is `app.photoship.Photoship`. Inside the sandbox these paths
resolve under `~/Library/Containers/<bundle-id>/Data/Library/`.

## Locations

| Path | Contents | Safe to delete? |
|---|---|---|
| `Application Support/<bundle-id>/settings.json` | `AppSettings` | Yes. Recent folders and export defaults are lost |
| `Application Support/<bundle-id>/folders/<folderID>.json` | `FolderState`: metadata index + style assignments | Yes. Style choices for that folder are lost |
| `Caches/<bundle-id>/thumbnails/<aa>/<sha256>.jpg` | Thumbnail JPEGs (quality 0.8, max 512 px) | Yes. They are regenerated |
| `Logs/<bundle-id>/` | Unified logging only (os_log); no files of its own | — |

The app MUST NOT create any file or folder inside a source photo folder (FR-030).

## Write rules

- All JSON is UTF-8 with sorted keys and written with `Data.write(options: .atomic)`.
- Writes are debounced to at most one per second per file and flushed on `applicationWillTerminate`.
- Each file has a top-level `schemaVersion`. A reader that finds a newer version than it knows
  treats the file as read-only and never overwrites it. An older version is migrated in memory and
  written back in the current version.
- Corrupt JSON is renamed to `<name>.corrupt-<timestamp>.json` and replaced with defaults. The
  user's photos are unaffected.

## `settings.json`

```json
{
  "schemaVersion": 1,
  "lastFolderID": "3f9c…",
  "recentFolders": [
    {
      "folderID": "3f9c…",
      "displayName": "Iceland 2025",
      "bookmark": "<base64 security-scoped bookmark>",
      "lastOpenedAt": "2026-11-28T10:15:00Z"
    }
  ],
  "exportDefaults": {
    "destinationBookmark": "<base64 security-scoped bookmark>",
    "jpegQuality": 90,
    "removeLocation": false
  }
}
```

- `recentFolders` is ordered most recent first, with at most 10 entries.

## `folders/<folderID>.json`

```json
{
  "schemaVersion": 1,
  "folderID": "3f9c…",
  "sortOrder": "captureDateAscending",
  "thumbnailSize": "medium",
  "photos": {
    "IMG_0042.HEIC": {
      "fileID": 12345678,
      "fileSize": 3481920,
      "modifiedAt": "2025-06-02T18:22:10Z",
      "captureDate": "2025-06-02T18:22:08Z",
      "pixelWidth": 4032,
      "pixelHeight": 3024,
      "orientation": 6,
      "cameraModel": "iPhone 16 Pro",
      "colorSpaceName": "Display P3"
    }
  },
  "assignments": {
    "IMG_0042.HEIC": { "styleID": "nostalgic", "strength": 80, "updatedAt": "2026-11-28T10:20:00Z" }
  }
}
```

- **Folder ID**: `folderID` is the SHA-256 hex of `"<volumeUUID>:<folder fileID>"`.
- **Metadata index**: an entry in `photos` is reused on the next open only if `fileSize` and
  `modifiedAt` still match the file on disk. Otherwise the file's header is re-read.
- **Assignments**: entries in `assignments` are keyed by file name and follow the rules in
  [data-model.md](../data-model.md#styleassignment).

## Thumbnail cache

- **Key**: SHA-256 of `"<absolute path>|<fileSize>|<modifiedAt epoch ms>|<maxPixelSize>"`. The
  first two hex characters are used as a subfolder name (`<aa>`).
- **Size limit**: 2 GB total, evicting least recently used files by access date. The limit is
  enforced at launch and after each folder scan.
