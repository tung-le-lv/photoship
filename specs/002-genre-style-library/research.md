# Phase 0 Research: Genre Style Library

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md) | **Date**: 2026-11-28

This builds on feature 001's design ([001 research](../001-photo-style-viewer/research.md)): the
same Swift 6 / SwiftUI / AppKit / Core Image stack and the same style pipeline. Only the decisions
that are new or change for this feature are recorded here.

Measurements were taken on the reference machine (MacBook Air M1, 8 GB, release build) on
2026-11-28:

| Measurement | Value |
|---|---|
| Building one 64³ LUT | 4.1 ms |
| All 8 current LUTs, built in parallel at launch | 34 ms |
| Memory for one 64³ LUT | 4 MB, so 224 MB for 56 styles |
| Building one 33³ LUT | 0.6 ms |

---

## R1. Where genres are defined

**Decision**: Genres are data, like styles.
- **`genres.json`** sits next to the style files and lists each genre's `id`, display `name`
  and `order`.
- **Each style file** gains a required `genre` field (a genre id). Its `sortIndex` becomes the
  order *within* its genre.
- **The style schema version goes to 2.** The bundled files are updated together, and the strict
  decoder accepts version 2 only.

**Rationale**: Constitution IV (styles are data). Adding a style or regrouping genres stays a
data change. Making `genre` required means a new style can't silently land outside every genre
(FR-002: "every style belongs to exactly one genre").

**Alternatives considered**:
- **A genre table in code:** this would break the rule that styles are data.
- **An optional `genre` field kept at schema 1:** a missing genre would slip through validation.
- **A folder per genre:** the folder layout would become part of the contract and makes
  validation messages harder to read.

## R2. Building LUTs and memory

**Decision**: Build LUTs **on first use**, not at launch, and keep them in a **bounded LRU cache
of 16 LUTs** (64 MB).
- **At launch:** the catalog only parses and validates the 56 JSON files, which is fast and
  needs no LUTs.
- **On first use:** the first render of a style builds its LUT (about 4 ms) on the rendering
  thread.
- **Concurrent requests:** two requests for the same style share one build.
- **Eviction:** the least recently used LUT is dropped first.

**Rationale**:
- **Main thread:** building all 56 up front costs about 230 ms, and doing it while the app model
  starts would block the main thread far beyond Constitution III's 50 ms limit.
- **Memory:** 224 MB resident is a poor trade on an 8 GB machine.
- **Speed:** a 4 ms build on first use fits easily in the 150 ms style-switch budget.
- **Cache size:** 16 covers the 9 favorites plus the panel rows on screen.

**Alternatives considered**:
- **Build everything in the background at launch:** costs memory for styles the user may never
  touch, and is still 224 MB.
- **Smaller 33³ cubes:** 0.6 ms and 0.6 MB each, but they would subtly change the original 8
  looks (their references are locked at 64³), which FR-005 and SC-008 forbid.
- **Disk-cached LUTs:** more machinery than a 4 ms build is worth.

## R3. New effect kinds: haze and glow

**Decision**: Add two effects (FR-006).

- **`adjustments.haze`** `{ amount 0…1, warmth −1…1 }`. This is a per-pixel color step, so it is
  baked into the LUT. It is applied after split toning: each color moves toward a light,
  slightly desaturated haze color (warm or cool by `warmth`), more strongly in shadows and
  midtones than in highlights. That gives the "atmosphere" of Misty Morning and Overcast Soft.
- **`effects.glow`** `{ amount 0…1, radius 0…1, threshold 0…1 }`. This is spatial, so it is a
  stage-2 effect. Highlights above `threshold` are isolated, blurred with a Gaussian radius of
  `radius × 3%` of the image's short edge, and added back scaled by `amount`. It runs right
  after the LUT and before grain and vignette, so grain isn't bloomed. Used by Bright & Airy,
  Romantic Pastel, Neon Night and others.

**Rationale**:
- **Haze needs no new spatial code:** as a per-pixel step it costs nothing extra at render time
  and inherits the LUT's determinism.
- **Glow follows the grain pattern:** its radius is relative to the image size, so preview and
  export match (FR-006, SC-008 in feature 001).
- **Allowed by the constitution:** Constitution IV permits pipeline changes for a new kind of
  adjustment.

**Alternatives considered**:
- **Depth-based haze:** no depth data exists for ordinary photos.
- **Core Image's bloom filter:** less control over the threshold, and its radius is in absolute
  pixels, so it would break preview/export parity unless scaled by hand anyway.
- **Faking glow with tone curves:** it doesn't spread light, so it doesn't read as glow.

## R4. Authoring and checking 48 new looks

**Decision**: Hand-author each new style as JSON from the FR-002 intent. Review all of them in a
generated contact sheet (style × fixture), lock them with reference images, and add automated
guards:

1. **Distinctness (SC-004):** render every style once on `scene-landscape.jpg` at 256 px, then
   compare every pair (1,540 pairs) and each style against Original. Every mean difference must
   be at least 3 levels. Any failing pair is listed by name so the looks can be pulled apart.
2. **Genre coverage (SC-001):** at least 56 styles and 12 genres, at least 2 styles per genre,
   no orphan genres, no unknown genre ids.
3. **Original 8 unchanged (FR-005, SC-008):** their existing reference images under
   `references/<id>/` must still pass without being regenerated, and their ids are fixed in a
   test list.
4. **Trademark denylist and whole-word name check:** inherited from feature 001 and applied to
   all 56.

**Rationale**: This turns "56 distinct, useful looks" into checks that fail loudly. Rendering
56 small images and comparing pairs takes well under 2 seconds.

**Alternatives considered**: Generating looks procedurally from parameter sweeps (the result
would be near-duplicates without genre intent).

## R5. Reference images at this size

**Decision**: Keep 5 fixtures × 256 px per style, giving 280 references of about 14 KB each,
about 4 MB in total.

**Rationale**: Every style gets the same coverage as the original 8 (Constitution V). The
repository grows by about 3.5 MB, which is acceptable.

**Alternatives considered**: 3 fixtures for new styles only (uneven coverage). Storing LUTs
instead of images (that tests the builder, not the rendered look).

## R6. Panel layout, scrolling and previews

**Decision**:
- **Layout:** the style panel becomes a `ScrollView` + `LazyVStack(pinnedViews: .sectionHeaders)`
  with a Favorites section first, then one collapsible `Section` per genre.
- **Previews:** only rows on screen exist, and each row's `.task` loads its mini-preview and is
  cancelled when it scrolls away. Mini-previews render from the grid thumbnail (192 px) through
  the shared renderer and are cached in the thumbnail service's memory cache, keyed by style.
- **Search:** a search field pinned at the top filters the list; see R7.
- **Collapsed sections:** stored in app settings (R8). Collapsing is an instant layout change,
  with no re-render.

**Rationale**: SC-003 (headings within 0.1 s, visible previews within 0.5 s). Lazy rows keep the
work proportional to what's on screen, not to the size of the library. Pinned headers keep you
oriented in a long list.

**Alternatives considered**:
- **A SwiftUI `List` with `OutlineGroup`:** less control over pinned headers and the favorites
  drag order.
- **An NSOutlineView:** more AppKit code than 56 rows need.

## R7. Search

**Decision**: Filter on each keystroke with a case- and accent-insensitive substring match
(`range(of:options: [.caseInsensitive, .diacriticInsensitive])`) against the style name, genre
name and description. Several words are combined with AND. Sections with no matches are
hidden, and an empty result shows "No styles match" with a Clear button. Search never changes
the applied style.

**Rationale**: FR-008 and FR-009. Matching 56 entries takes microseconds, well within SC-005's
0.1 s. Keywords from descriptions ("warm", "film", "moody") work because the FR-002 descriptions
use those words.

**Alternatives considered**: Fuzzy matching (surprising results at this size). A separate
keyword field in each style file (more data to maintain; descriptions already cover it).

## R8. Favorites and collapsed sections

**Decision**: Add two optional fields to `AppSettings` (settings.json):
- **`favoriteStyleIDs: [StyleID]?`**: nil means never set, which gives the default of the
  original 8 in their original order (FR-014).
- **`collapsedGenreIDs: [String]`**.

These additions are optional, so `schemaVersion` stays 1: older builds ignore the keys. Unknown
favorite ids, for example from a future version, are kept in the list but hidden and skipped for
shortcuts. ⌃1 to ⌃9 map to the first nine *known* favorites.

**Rationale**: FR-011 to FR-015. App-wide settings already live in this file (Constitution I and
II). Optional keys don't need a schema bump.

**Alternatives considered**: `UserDefaults` (splits app state across two stores). Per-folder
favorites (the spec says app-wide).

## R9. Style menu

**Decision**: The Style menu contains:
- **Original** (⌘⌫);
- **a Favorites submenu**, with ⌃1 to ⌃9 on the first nine favorites;
- **one submenu per genre**, in genre order;
- **Stronger and Weaker**, as before.

The fixed per-style ⌃n shortcuts are removed (FR-013).

**Rationale**: FR-010 and FR-013. Menu key equivalents work from submenus in AppKit, so the
shortcuts keep working without the menu open.

**Alternatives considered**: A flat menu of 56 items (unusable at this size).

## R10. Benchmarks for this feature

**Decision**: Extend `photoship-bench` as follows:
- **`style-switch`** now covers all 56 styles; the worst one is reported against 150 ms (SC-002).
  It now includes glow.
- **`catalog-load`** (new): parse and validate all style files, with no LUTs built. Budget:
  50 ms, the main-thread limit, which also keeps launch within SC-006's +0.3 s.
- **`lut-cold`** (new): first render of a style whose LUT isn't cached yet, at preview size.
  Budget: 150 ms (SC-002 with a cold cache).
- **`panel-previews`** (new): render 10 mini-previews at 192 px from a thumbnail, with LUTs
  built cold. Budget: 500 ms (SC-003).

**Rationale**: Constitution III requires benchmarks for every budgeted interaction this feature
touches.

## R11. Benchmark results and one justified change (added at implementation)

Full `photoship-bench` run on the reference machine (MacBook Air M1, 8 GB, 2026-11-28),
results in [bench-results.json](bench-results.json). Every metric is within budget, and the
four new style metrics are far under:

| Metric | Result | Budget |
|---|---|---|
| style-switch (worst of 56) | 34 ms | 150 ms |
| catalog-load | 6 ms | 50 ms |
| lut-cold | 31 ms | 150 ms |
| panel-previews | 55 ms | 500 ms |

**`export-100` went from 8.2 s to 9.9 s (+21%), and this is justified (Constitution III).** It is
not the same work getting slower. The benchmark cycles through every catalog style, so its mix
now includes the glow styles. Glow blurs highlights at full resolution (a sigma of about 60 px on
a 24 MP image), which is inherent to FR-006. Same-work exports didn't regress: `export-single`
(Nostalgic) measured 232 ms before and 225 ms after. The result is still 6× under the 60 s budget.
