# Contract: settings.json Additions

Extends [feature 001's app-data contract](../../001-photo-style-viewer/contracts/app-data.md#settingsjson).
Both keys are optional, so `schemaVersion` stays **1**. Older builds ignore them; when an older
build saves the file it drops them, and they fall back to their defaults.

```json
{
  "schemaVersion": 1,
  "favoriteStyleIDs": ["vivid", "misty-morning", "noir-film"],
  "collapsedGenreIDs": ["food", "wedding"],
  "lastFolderID": "…",
  "recentFolders": [],
  "exportDefaults": { "jpegQuality": 90, "removeLocation": false }
}
```

| Key | Type | Absent means | Rules |
|---|---|---|---|
| `favoriteStyleIDs` | array of style ids | Never set: the favorites are the original 8 in the old shortcut order (`vivid`, `nostalgic`, `natural`, `soft-portrait`, `cool-matte`, `golden-hour`, `monochrome`, `sepia`) | Ordered and unique. The first user edit writes the full list. Ids not in the catalog are kept but hidden and skipped for shortcuts |
| `collapsedGenreIDs` | array of genre ids | All sections expanded | Unordered; duplicates and unknown ids are ignored on read |

**Location**: unchanged. The file lives under Application Support, inside the app container when
sandboxed, never in a photo folder (FR-015, Constitution II).
