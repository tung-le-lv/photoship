# Implementation Plan: Genre Style Library

**Branch**: `002-genre-style-library` | **Date**: 2026-11-28 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/002-genre-style-library/spec.md`

## Summary

Grow Photoship's built-in styles from 8 to 56, organized into 12 photography genres, and make the
larger library easy to navigate: collapsible genre sections, search, genre submenus, and
favorites that own the ⌃1 to ⌃9 shortcuts.

The approach:
- **Data:** styles stay data. A new `genres.json` and a required `genre` field per style
  (schema v2).
- **Two new effects:** haze, baked into the LUT, and a size-relative glow.
- **Lazy LUTs:** built on first use and kept in a bounded cache, so launch time and memory don't
  grow with the library.
- **The original 8 are untouched:** same ids, same look, same reference images.

Rationale is in [research.md](research.md).

## Technical Context

**Language/Version**: Swift 6.4 toolchain, Swift 6 language mode (unchanged from 001)

**Primary Dependencies**: Apple frameworks only: SwiftUI, AppKit, ImageIO, Core Image. No new
dependencies.

**Storage**:
- **Bundled data:** 56 style files plus `genres.json` in `Sources/PhotoshipCore/Resources/styles/`.
- **App settings:** `settings.json` gains `favoriteStyleIDs` and `collapsedGenreIDs`
  ([contracts/settings-additions.md](contracts/settings-additions.md)).

**Testing**: swift-testing (`swift test`):
- reference images for all 56 styles;
- a pairwise distinctness check;
- genre coverage;
- the original 8 unchanged;
- favorites and settings persistence;
- search matching.

UI is checked through the quickstart scenarios.

**Target Platform**: macOS 14+ on Apple Silicon (unchanged)

**Project Type**: desktop-app (the existing SwiftPM package)

**Performance Goals**:

| Interaction | Budget | Source |
|---|---|---|
| Worst style switch, warm cache | ≤ 150 ms | SC-002 |
| First render of an uncached style (`lut-cold`) | ≤ 150 ms | SC-002, cold |
| Catalog parse at launch, no LUTs (`catalog-load`) | ≤ 50 ms | SC-006, Constitution III |
| Panel headings and names visible | ≤ 0.1 s | SC-003 |
| Visible mini-previews | ≤ 0.5 s | SC-003 |
| Search filtering per keystroke | ≤ 0.1 s | SC-005 |

**Constraints**:
- LUT memory is capped at 16 × 4 MB = 64 MB.
- No main-thread work over 50 ms, including at launch.
- The original 8 styles render pixel-identically to feature 001 (their references aren't
  regenerated).
- Original names only.

**Scale/Scope**:
- 56 styles in 12 genres: 48 new style files plus 8 updated with a genre.
- 2 new effect kinds and 1 new data file.
- Panel, menu and settings changes.
- 4 benchmark metrics: 1 extended, 3 new.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

Checked against Constitution v1.0.0.

| Rule | Status | How this plan complies |
|---|---|---|
| **I. Local-first**: offline, no data leaves the Mac | ✅ Pass | Styles and genres ship in the app bundle; favorites live in local `settings.json` |
| **II. Originals never modified**; app data outside photo folders | ✅ Pass | No change to file handling or export paths; new settings live in Application Support (FR-015) |
| **III. Performance budgets**; work off the main thread; bounded memory | ✅ Pass (design) | Lazy LUTs keep launch parsing under 50 ms and cap LUT memory at 64 MB (R2); lazy panel rows (R6); new and extended benchmarks (R10) |
| **III.** A regression over 10% blocks | ✅ Pass | Existing metrics are re-run; `style-switch` now covers all 56 styles |
| **IV. Styles are deterministic data**; adding a style needs no code | ✅ Pass | Genres and styles are JSON (R1). New code is only for the two new *kinds* of adjustment (haze, glow), which IV explicitly allows. Glow is size-relative, so preview matches export (R3) |
| **V. Pragmatic testing**; every built-in style is tested | ✅ Pass | References for all 56, determinism, strength 0, parity, distinctness, coverage, original-8 lock (R4, R5) |
| **Platform**: original style names and recipes | ✅ Pass | Original names (spec FR-002); the trademark denylist test covers all 56 |
| **Workflow**: build, tests and benchmarks before landing | ✅ Pass | Documented in [quickstart.md](quickstart.md) |

**Gate result (pre-research)**: PASS. No violations.

**Gate result (post-design re-check)**: PASS. The schema bump to v2 only affects bundled files,
and the strict decoder and validation tests change with it. The settings additions are optional
keys under `schemaVersion` 1, so older builds ignore them. Nothing in the design writes outside
Application Support.

## Project Structure

### Documentation (this feature)

```text
specs/002-genre-style-library/
├── plan.md              # This file
├── research.md          # Decisions R1–R10
├── data-model.md        # Genre, Style additions, Favorites, panel preferences, LUT cache
├── quickstart.md        # Build, run and validation guide
├── contracts/
│   ├── style-definition.schema.json  # Style schema v2 (genre, haze, glow)
│   ├── genres.schema.json            # genres.json format
│   ├── settings-additions.md         # New settings.json keys and defaults
│   └── ui-commands-delta.md          # Panel, search, favorites, Style menu changes
├── checklists/requirements.md
└── tasks.md             # Phase 2 (/speckit-tasks)
```

### Source Code (changes to the existing layout)

```text
Sources/PhotoshipCore/
├── Resources/styles/
│   ├── genres.json                    # NEW: 12 genres (id, name, order)
│   ├── <8 existing>.json              # CHANGED: schemaVersion 2, genre added; looks unchanged
│   └── <48 new>.json                  # NEW: one file per FR-002 style
├── Styles/
│   ├── StyleDefinition.swift          # CHANGED: v2 schema, genre, haze, glow, validation
│   ├── Genre.swift                    # NEW: Genre model and genres.json loading
│   ├── LUTBuilder.swift               # CHANGED: haze step at the end of ColorPipeline
│   ├── LUTCache.swift                 # NEW: lazy, deduplicated, LRU(16) LUT cache
│   ├── StyleCatalog.swift             # CHANGED: genres, lazy LUTs, grouping, search
│   └── StyleRenderer.swift            # CHANGED: glow stage; LUTs from LUTCache
├── Persistence/AppSettings.swift      # CHANGED: favoriteStyleIDs, collapsedGenreIDs
└── Styles/StyleSearch.swift           # NEW: case- and accent-insensitive matcher

Sources/Photoship/
├── AppModel.swift                     # CHANGED: favorites, collapsed genres, search text
├── Styles/StylePanelView.swift        # CHANGED: search, Favorites, collapsible pinned sections
├── Styles/FavoritesSection.swift      # NEW: favorites list with drag reordering
└── Commands/AppCommands.swift         # CHANGED: Favorites and genre submenus; ⌃1–⌃9 → favorites

Sources/photoship-bench/Metrics/
├── StyleMetrics.swift                 # CHANGED: all styles; catalog-load, lut-cold, panel-previews
└── (others unchanged)

Tests/PhotoshipCoreTests/
├── Styles/StyleCatalogTests.swift     # CHANGED: v2 schema, genres, coverage, original-8 lock
├── Styles/StyleDistinctnessTests.swift# NEW: pairwise mean difference ≥ 3 (SC-004)
├── Styles/EffectsTests.swift          # NEW: haze and glow behavior, glow resolution independence
├── Styles/LUTCacheTests.swift         # NEW: laziness, dedupe, LRU bound
├── Styles/StyleSearchTests.swift      # NEW: matching rules
├── Persistence/AppSettingsTests.swift # CHANGED: favorites default, order, unknown ids
└── Fixtures/references/<56 ids>/      # 48 NEW reference folders; the original 8 unchanged
```

**Structure Decision**: Same single SwiftPM package. All new logic (genres, LUT cache, search,
effects, favorites model) lives in `PhotoshipCore`, where it's tested headlessly. The app layer
only changes the panel, the menu and the model wiring.

## Complexity Tracking

> **Fill ONLY if Constitution Check has violations that must be justified**

No violations. Nothing to justify.
