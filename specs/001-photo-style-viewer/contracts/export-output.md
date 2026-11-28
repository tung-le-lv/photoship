# Contract: Export Output

What an export writes to disk. These rules are user-visible and covered by tests in
`Tests/PhotoshipCoreTests/Export/`. Implements FR-021 to FR-028 and Constitution II.

## Files written

- **Allowed**: exactly one JPEG per exported photo, in the user-chosen destination folder.
- **Temporary**: during writing, one temp file per in-flight photo, named
  `.photoship-<UUID>.tmp`, in that same folder. It is always removed, or renamed into place,
  before the job ends.
- **Never**: nothing else is written to the destination. Nothing at all is written to the
  source folder, unless it is also the chosen destination, and then only export files.

## File name

```text
<base>-<styleID>.jpg             first choice
<base>-<styleID>-2.jpg           if the first exists
<base>-<styleID>-3.jpg           and so on, up to -9999, then the item fails with destinationUnwritable
```

- `<base>`: the source file name without its last extension. `IMG_0042.HEIC` becomes `IMG_0042`,
  and `trip.2024.jpg` becomes `trip.2024`.
- `<styleID>`: the style's `id`, for example `nostalgic` or `soft-portrait`.
- The extension is always lowercase `.jpg`.
- Collisions are checked case-insensitively, because APFS volumes are case-insensitive by default.
- Names are decided per item at commit time, not up front, so two items whose bases differ only
  in case cannot collide.

| Source | Style | Destination already has | Result |
|---|---|---|---|
| `IMG_0042.HEIC` | Nostalgic | — | `IMG_0042-nostalgic.jpg` |
| `IMG_0042.jpg` | Nostalgic | `IMG_0042-nostalgic.jpg` | `IMG_0042-nostalgic-2.jpg` |
| `beach.png` | Soft Portrait | `beach-soft-portrait.jpg`, `-2.jpg` | `beach-soft-portrait-3.jpg` |

## Commit protocol (no overwrite, no partial files)

1. Render the full-resolution image and encode it to `.photoship-<UUID>.tmp`.
2. `renamex_np(tmp, candidate, RENAME_EXCL)`.
   - On success, the item is `exported(candidate)`.
   - On `EEXIST`, try the next suffix and repeat step 2.
   - On any other error, delete the temp file and mark the item `failed`.
3. On cancel, in-flight items finish their current step, temp files are deleted, and finished
   files stay.
4. At job start, delete any leftover `.photoship-*.tmp` files older than 1 hour in the
   destination. These only exist after a crash.

## Image content

| Property | Value |
|---|---|
| Format | Baseline JPEG, 8-bit. ImageIO chooses the chroma subsampling; it isn't exposed through public API |
| Quality | `ExportSettings.jpegQuality` (50 to 100, default 90) |
| Dimensions | Same as the source after orientation is applied (full resolution) |
| Orientation | Pixels are rotated upright, and EXIF Orientation is set to 1 |
| Color | Converted to sRGB IEC61966-2.1, with the profile embedded |
| Pixels | Rendered by the same `StyleRenderer` used for preview, at the assignment's strength |

## Metadata

| Source metadata | In the export |
|---|---|
| EXIF (capture date, exposure, lens, camera) | Copied |
| TIFF (Make, Model, DateTime) | Copied. `Software` is set to `Photoship <version>` |
| IPTC | Copied |
| GPS | Copied, unless `removeLocation` is true, in which case the whole GPS dictionary is removed |
| Embedded thumbnail | Regenerated from the styled image |
| Maker notes | Not copied (may describe the unstyled image) |
| Pixel dimensions | Updated to the exported size |

## Export summary (FR-026)

Shown at the end of the job: the number exported, the number skipped (no style or unreadable),
and the number failed, each with its reason. It also offers "Show in Finder" for the destination.
