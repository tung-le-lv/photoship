# Data Model: Genre Style Library

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md) | **Date**: 2026-11-28

This extends [feature 001's data model](../001-photo-style-viewer/data-model.md). Entities not
listed here (Photo, PhotoFolder, StyleAssignment, ExportJob and others) are unchanged.

```text
Genre 1 ──< Style (2..n)
AppSettings 1 ── Favorites (ordered StyleIDs) ── PanelPreferences (collapsed GenreIDs)
StyleCatalog 1 ── LUTCache (≤ 16 baked LUTs)
```

---

## Genre (new)

| Field | Type | Notes |
|---|---|---|
| `id` | `GenreID` (String) | Lowercase kebab-case, unique |
| `name` | `String` | Display name, 1 to 24 characters |
| `order` | `Int` | Position in the panel and menu; unique, ≥ 0 |

**Validation** (catalog load and tests):
- Every genre has at least 2 styles (SC-001).
- Every style's `genre` refers to a genre that exists.
- There are at least 12 genres.

**The 12 genres** (`genres.json`, from spec FR-002):

| order | id | name |
|---|---|---|
| 0 | `everyday` | Everyday |
| 1 | `portrait` | Portrait |
| 2 | `landscape` | Landscape & Nature |
| 3 | `street` | Street & Urban |
| 4 | `light` | Light & Time of Day |
| 5 | `cinematic` | Cinematic |
| 6 | `vintage` | Vintage & Film Era |
| 7 | `black-white` | Black & White |
| 8 | `food` | Food & Product |
| 9 | `wedding` | Wedding & Events |
| 10 | `travel` | Travel & Seasons |
| 11 | `matte` | Matte & Minimal |

## Style (changed)

Feature 001's `Style` (`id`, `name`, `description`, `sortIndex`, `kind`, `adjustments`, `effects`,
runtime `lut`) changes as follows:

| Field | Change |
|---|---|
| `genre` | **New, required.** A `GenreID` |
| `sortIndex` | **Redefined:** the order *within* the genre (≥ 0, unique within the genre) |
| `adjustments.haze` | **New, optional.** `{ amount 0…1, warmth −1…1 }`, baked into the LUT (research R3) |
| `effects.glow` | **New, optional.** `{ amount 0…1, radius 0…1, threshold 0…1 }`, a spatial stage after the LUT (research R3) |
| `lut` | **No longer built at load.** It comes from `LUTCache` on first use (research R2) |
| `schemaVersion` | **Now 2** |

**Validation** additions: `genre` refers to a known genre, plus the ranges above. The 001 rules
(id pattern, reserved `original`, name ≤ 24, description ≤ 80, tone-curve shape, trademark
denylist) still apply.

**Fixed ids**: the original 8 (`vivid`, `nostalgic`, `natural`, `soft-portrait`, `cool-matte`,
`golden-hour`, `monochrome`, `sepia`) never change id, adjustments or effects (FR-005). Only
`schemaVersion`, `genre` and `sortIndex` are edited in their files.

> **Superseded after implementation.** The app is about photographic *styles*, so the styles
> were regrouped by look instead of by photo subject, and 39 styles were added (95 in all).
> The `genre` field and `genres.json` keep their names, but now hold 15 families:
> `natural` Clean & Natural, `vibrant` Vibrant & Bold, `bright-airy` Bright & Airy, `soft-dreamy`
> Soft & Dreamy, `portrait` Portrait (regional and editorial portrait looks), `warm` Warm & Golden, `cool` Cool & Icy, `moody` Dark & Moody, `matte` Matte &
> Faded, `color-film` Color Film, `retro-camera` Retro Cameras, `cinematic` Cinematic,
> `night-neon` Night & Neon, `black-white` Black & White, `toned` Toned & Alt Process. Style ids
> are unchanged, so saved assignments and favorites still resolve. The current id-by-family
> list is `StyleCatalogTests.expectedByGenre`. The table below is the original feature 002 list.

**All 56 style ids by genre (feature 002)** (`genre`: ids in `sortIndex` order):

| Genre | Style ids |
|---|---|
| `everyday` | `natural`, `vivid` |
| `portrait` | `soft-portrait`, `warm-portrait`, `bright-and-airy`, `moody-portrait`, `high-key`, `low-key` |
| `landscape` | `lush-green`, `alpine-clear`, `desert-warm`, `autumn-gold`, `misty-morning`, `deep-ocean` |
| `street` | `street-grit`, `urban-teal`, `concrete`, `neon-night`, `rainy-city` |
| `light` | `golden-hour`, `blue-hour`, `sunset-glow`, `midday-crisp`, `overcast-soft` |
| `cinematic` | `teal-and-orange`, `noir-film`, `silver-wash`, `muted-epic`, `night-drive` |
| `vintage` | `nostalgic`, `faded-print`, `seventies-warm`, `instant-print`, `cross-process`, `expired-film` |
| `black-white` | `monochrome`, `sepia`, `high-contrast-bw`, `soft-gray`, `silver-tone`, `cyanotype` |
| `food` | `fresh-food`, `rustic-table`, `clean-product`, `cafe-warm` |
| `wedding` | `romantic-pastel`, `ivory-elegance`, `celebration` |
| `travel` | `tropical`, `winter-frost`, `spring-bloom`, `harvest` |
| `matte` | `cool-matte`, `warm-matte`, `pastel-matte`, `clean-minimal` |

## Favorites (new; stored in AppSettings)

| Field | Type | Notes |
|---|---|---|
| `AppSettings.favoriteStyleIDs` | `[StyleID]?` | Ordered. `nil` means never set, so the default applies |

**Rules**:
- **Default (FR-014):** when `nil`, the favorites are `vivid, nostalgic, natural, soft-portrait,
  cool-matte, golden-hour, monochrome, sepia`. This is the order of the old ⌃1 to ⌃8 shortcuts.
- **Uniqueness:** a style id appears at most once. Marking an existing favorite again does
  nothing.
- **Marking:** a newly marked favorite is appended to the end.
- **Unmarking:** removes the id.
- **Reordering:** dragging moves the id within the list.
- **Effect of the first edit:** writes the full list (the list is no longer `nil`).
- **Shortcuts (FR-013):** ⌃n (n = 1…9) applies the n-th favorite *that exists in the catalog*.
  Unknown ids are kept but skipped and hidden.
- **Scope (FR-011):** favorites are app-wide, not per folder.

## PanelPreferences (new; stored in AppSettings)

| Field | Type | Notes |
|---|---|---|
| `AppSettings.collapsedGenreIDs` | `[GenreID]` | Default `[]`, so all sections are expanded |

**Rules**:
- Collapsing or expanding toggles membership and is saved with the usual debounce.
- Unknown ids are ignored.
- The Favorites section can't be collapsed.

## StyleSearch (new, runtime only)

| Field | Type | Notes |
|---|---|---|
| `query` | `String` | Panel search text; not persisted |

**Matching (FR-008)**:
- The query is split on whitespace into terms.
- A style matches when **every** term appears in its name, genre name or description, ignoring
  case and accents.
- An empty query matches everything.
- Results keep genre order and within-genre order. Empty genres are hidden.

## LUTCache (new, runtime only)

| Field | Type | Notes |
|---|---|---|
| `capacity` | `Int` | 16 LUTs (64 MB) |
| `entries` | `StyleID → (lut: Data, lastUsed: tick)` | |
| `inflight` | `StyleID → shared build` | Concurrent first uses share one build |

**State per style**:

```text
not built ──first render──► building ──done──► cached ──16 newer styles used──► evicted (not built)
```

Rendering is identical whether the LUT was just built or came from the cache, because the
build is deterministic.
