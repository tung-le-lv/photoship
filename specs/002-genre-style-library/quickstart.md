# Quickstart: Validate the Genre Style Library

How to prove the feature works. The build and run setup is the same as feature 001
([001 quickstart](../001-photo-style-viewer/quickstart.md)).

## Automated checks

| Command | Proves | Covers |
|---|---|---|
| `swift test --filter StyleCatalogTests` | 56 styles and 12 genres load; schema v2 validates strictly; at least 2 styles per genre; the original 8 ids are present; trademark denylist | FR-001 to FR-003, SC-001 |
| `swift test --filter StyleRendererTests` | Every style matches its reference images, is deterministic, renders identically to the input at strength 0, and is resolution-independent. **The original 8 pass without their references being regenerated** | FR-004, FR-005, FR-016, SC-008 |
| `swift test --filter StyleDistinctnessTests` | Every pair of styles, and each style versus Original, differs by ≥ 3 mean levels | SC-004 |
| `swift test --filter EffectsTests` | Haze lifts shadows more than highlights; glow brightens only around highlights; glow matches across 1x and 2x renders | FR-006 |
| `swift test --filter LUTCacheTests` | LUTs are built lazily; concurrent first uses share one build; at most 16 are kept; renders are identical after eviction | research R2 |
| `swift test --filter StyleSearchTests` | Case- and accent-insensitive AND matching over name, genre and description | FR-008 |
| `swift test --filter AppSettingsTests` | Default favorites, ordering, unknown ids, collapsed genres round-trip | FR-011 to FR-015 |
| `swift test --filter PreviewExportParityTests` | Preview matches export for all 56 styles, including glow | FR-004, FR-006 |
| `swift run -c release photoship-bench --only style-switch,catalog-load,lut-cold,panel-previews` | All the new budgets | SC-002, SC-003, SC-006 |

### Reference images for new styles

After authoring or tuning a new style:

```sh
PHOTOSHIP_UPDATE_REFERENCES=1 swift test --filter "StyleRendererTests/matchesReferenceImage"
git status Tests/PhotoshipCoreTests/Fixtures/references   # the original 8 folders must show NO changes
```

Review the new PNGs, for example as a contact sheet, before committing.

## Manual scenarios

Run with `scripts/bundle-app.sh` and `open build/Photoship.app`.

### A. The library (US1)

1. Open a folder and a photo, then press ⌥⌘S. The panel shows Favorites (the original 8), then 12
   genre sections in this order: Everyday … Matte & Minimal.
2. Apply one style from each genre. Each appears with no noticeable wait. Hold `\` to compare, and
   drag Strength.
3. Select 10 photos in the grid and apply "Blue Hour". All 10 show a "Blue Hour" chip. Export them
   and you get files named `*-blue-hour.jpg`.
4. Open a folder styled with feature 001's styles. The chips and looks are unchanged.

### B. Finding styles (US2)

1. Type "warm" in the search field. Only matching styles remain, still grouped by genre. Type
   "zzz" and the panel says no styles match; Clear Search brings everything back.
2. Type "cafe" (no accent). Café Warm is found.
3. Collapse Food & Product and Wedding & Events, quit, and relaunch. Both are still collapsed.
4. Open the Style menu. You see Favorites, one submenu per genre, and Original.

### C. Favorites (US3)

1. Before changing anything, press ⌃1 to ⌃8. They apply Vivid … Sepia, as before.
2. Star Misty Morning and Noir Film. They appear at the end of Favorites; ⌃9 applies Misty Morning.
3. Drag Noir Film to the top. ⌃1 now applies Noir Film.
4. Unstar Vivid. It leaves Favorites but stays in Everyday.
5. Quit and relaunch. The favorites and their order persist.

## UI performance checks

| Check | How | Pass |
|---|---|---|
| Panel opens | Open the panel on a photo with an empty LUT cache (fresh launch) | Names immediately; visible previews ≤ 0.5 s |
| Panel scroll | Fling-scroll the full list with the FPS overlay on (debug build) | ≥ 58 fps; previews fill in without blocking |
| Launch | Launch time compared with the 001 build, using the `FolderOpen` signpost and time to window | ≤ +0.3 s |

## Done when

- [ ] `swift test` passes, with the original 8 references unchanged in git.
- [ ] `photoship-bench` exits 0 on the reference machine.
- [ ] Manual scenarios A to C pass.
