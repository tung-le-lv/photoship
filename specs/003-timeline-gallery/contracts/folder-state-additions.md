# Contract: Folder State Additions

Extends [feature 001's folder file](../../001-photo-style-viewer/contracts/app-data.md#foldersfolderidjson).
All additions are optional keys, so `schemaVersion` stays **1** and older builds ignore them.

```json
{
  "schemaVersion": 1,
  "sortOrder": "captureDateDescending",
  "thumbnailSize": "medium",
  "zoomLevel": "month",
  "photos": {
    "IMG_0042.HEIC": { "captureDate": "2025-06-02T16:22:08.000Z", "captureUTCOffset": 7200, "…": "…" }
  }
}
```

| Key | Values | Absent means |
|---|---|---|
| `zoomLevel` | `large`, `medium`, `small`, `week`, `month`, `year` | Migrate from `thumbnailSize` (same names), else `medium` |
| `photos.<name>.captureUTCOffset` | seconds, −50400 … 50400 | Unknown; the local day uses the Mac's current time zone |

**Write rules**:
- **`thumbnailSize`:** still written, as the zoom level's day-level equivalent (Month is written
  as `small`), so older builds keep a sensible size.
- **Default sort:** new folder state (no file yet) defaults `sortOrder` to `captureDateDescending`.
  Files from before the timeline (those without `zoomLevel`) that stored `captureDateAscending`,
  the old default, also move to `captureDateDescending`. Any other stored order (`fileName`, or
  any order saved by this version) is kept.
