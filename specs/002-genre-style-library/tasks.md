---

description: "Task list for Genre Style Library"
---

# Tasks: Genre Style Library

**Input**: Design documents from `/specs/002-genre-style-library/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md),
[data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: Included where Constitution V requires them: every built-in style (references,
determinism, strength 0, parity), the pipeline's new effects, the LUT cache, search, and settings
persistence. Panel and menu UI are checked through the manual scenarios in
[quickstart.md](quickstart.md). Testing is pragmatic, not test-first: write each test alongside or
right after the code it covers, and make it pass before the phase checkpoint.

**Organization**: Tasks are grouped by user story so each can be delivered and checked on its own.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: The user story this belongs to (US1, US2, US3)
- Paths are relative to the repository root, following [plan.md](plan.md#source-code-changes-to-the-existing-layout)

## Path Conventions

- `Sources/PhotoshipCore/`: logic (tested by `swift test`)
- `Sources/PhotoshipCore/Resources/styles/`: style and genre data
- `Sources/Photoship/`: SwiftUI/AppKit app
- `Sources/photoship-bench/`: benchmarks
- `Tests/PhotoshipCoreTests/`: tests, fixtures and reference images

---

## Phase 1: Setup

**Purpose**: Genre data and a review tool for authoring looks.

- [X] T001 Create `Sources/PhotoshipCore/Resources/styles/genres.json` following
  [contracts/genres.schema.json](contracts/genres.schema.json), with the 12 genres from
  data-model.md (`Genre.id`, `Genre.name`, `Genre.order`).
- [X] T002 [P] Add `scripts/style-sheet.swift`, run with
  `swift scripts/style-sheet.swift <out.png> [style-id…]`. It renders a contact sheet (style rows
  × the 5 chart fixtures, grouped by genre with labels) from
  `Tests/PhotoshipCoreTests/Fixtures/references/` for reviewing looks by eye (research R4).
  Promote the throwaway sheet script from feature 001 into this file.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Schema v2, genres in the catalog, lazy LUTs. Every story depends on these.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

- [X] T003 [P] Create `Sources/PhotoshipCore/Styles/Genre.swift`:
  - a `Genre` model (data-model.md `Genre.id`, `Genre.name`, `Genre.order`);
  - a `GenreID` type alias;
  - strict decoding of `genres.json` (unknown keys rejected, `schemaVersion` 1);
  - validation: unique ids and orders, id pattern, name 1–24 characters.
- [X] T004 [P] Update `Sources/PhotoshipCore/Styles/StyleDefinition.swift` to schema v2
  ([contracts/style-definition.schema.json](contracts/style-definition.schema.json)):
  - `currentSchemaVersion` 2 (data-model.md `Style.schemaVersion`);
  - the required `genre` (data-model.md `Style.genre`);
  - `sortIndex` as the order within the genre (data-model.md `Style.sortIndex`);
  - the optional `Haze` struct in `ColorAdjustments` (data-model.md `Style.adjustments.haze`);
  - the optional `Glow` struct in `SpatialEffects` (data-model.md `Style.effects.glow`).

  Also extend `decodeStrict` with the new allowed keys and `validate()` with their ranges.
- [X] T005 Migrate the original 8 style files in `Sources/PhotoshipCore/Resources/styles/`
  (`vivid`, `nostalgic`, `natural`, `soft-portrait`, `cool-matte`, `golden-hour`, `monochrome`,
  `sepia`) to `"schemaVersion": 2`, adding `genre` and the within-genre `sortIndex` from
  data-model.md. **Do not touch `adjustments` or `effects`** (FR-005). Depends on T001 and T004.
- [X] T006 [P] Create `Sources/PhotoshipCore/Styles/LUTCache.swift`, a thread-safe cache:
  - LRU with the capacity from data-model.md `LUTCache.capacity` (16);
  - entries keyed by style id with a last-used tick (data-model.md `LUTCache.entries`);
  - concurrent first uses share one build (data-model.md `LUTCache.inflight`);
  - `lut(for: StyleDefinition) -> Data` builds through `LUTBuilder.cubeData`;
  - a `bakedCount` counter for tests and benchmarks.
- [X] T007 Rework `Sources/PhotoshipCore/Styles/StyleCatalog.swift`:
  - load `genres.json` plus all style files with no LUTs built at init (data-model.md
    `Style.lut` is lazy);
  - reject a style whose `genre` is unknown;
  - expose `genres: [Genre]`, `styles(in: GenreID) -> [Style]` ordered by `sortIndex`, and
    `genre(of: StyleID)`;
  - keep `styles` in genre order, then within-genre order;
  - give `Style.lut` a computed accessor through a shared `LUTCache`.

  Depends on T003, T004 and T006.
- [X] T008 Update `Sources/PhotoshipCore/Styles/StyleRenderer.swift` to get each LUT from the
  catalog's `LUTCache` on first render. Rendering output must not change for the original 8.
  Depends on T007.
- [X] T009 [P] Write `Tests/PhotoshipCoreTests/Styles/LUTCacheTests.swift`:
  - no LUT is built at catalog load;
  - the first render builds exactly one;
  - 8 concurrent first renders of one style build once;
  - after using 17 styles only 16 remain;
  - a render after eviction is byte-identical to the one before (research R2).
- [X] T010 Update `Tests/PhotoshipCoreTests/Styles/StyleCatalogTests.swift`:
  - v2 strict decoding, including rejecting `schemaVersion` 1 and an unknown `genre`;
  - genre loading;
  - the original 8 ids are present with `genre` set;
  - replace the fixed `expectedOrder` list with catalog order checks.

  Also update `StyleTestSupport.styleIDs` in `Tests/PhotoshipCoreTests/Styles/StyleRendererTests.swift`
  to read every id from `StyleCatalog.bundled`, so all style tests cover new styles automatically.
- [X] T011 Run `swift test` **without** `PHOTOSHIP_UPDATE_REFERENCES`. The existing references in
  `Tests/PhotoshipCoreTests/Fixtures/references/{vivid,…,sepia}/` must pass unchanged
  (FR-005, SC-008). Confirm with `git status Tests/PhotoshipCoreTests/Fixtures/references`.

**Checkpoint**: The app behaves exactly as in feature 001, but with the v2 schema, genres and lazy
LUTs. All tests pass. The `catalog-load` cost is already small.

---

## Phase 3: User Story 1 - Choose from a large library of genre styles (Priority: P1) 🎯 MVP

**Goal**: 56 styles in 12 genres. Every style works with preview, compare, strength, batch apply
and export. The panel groups styles by genre.

**Independent Test**: The panel shows 12 genre sections and 56 styles. One style from each genre
previews, compares and exports. The original 8 look identical to before. This is Scenario A in
[quickstart.md](quickstart.md).

### Tests for User Story 1

- [X] T012 [P] [US1] Write `Tests/PhotoshipCoreTests/Styles/EffectsTests.swift`:
  - **haze** (data-model.md `Style.adjustments.haze`): on the gray ramp, shadows rise more than
    highlights, and positive and negative `warmth` shift color warm and cool;
  - **glow** (data-model.md `Style.effects.glow`): it brightens pixels next to highlights and
    leaves dark flat areas within tolerance;
  - **glow resolution independence:** a 1024 px render matches a downscaled 2048 px render, using
    the baseline method of the feature 001 tests.
- [X] T013 [P] [US1] Write `Tests/PhotoshipCoreTests/Styles/StyleDistinctnessTests.swift`
  (SC-004). Render every style once on `charts/scene-landscape.jpg` at 256 px. Assert a mean
  difference of at least 3 levels for every pair and for each style against Original, and list
  every failing pair by id.
- [X] T014 [P] [US1] Add coverage tests to `Tests/PhotoshipCoreTests/Styles/StyleCatalogTests.swift`
  (SC-001, FR-002):
  - at least 56 styles and 12 genres;
  - every genre has at least 2 styles;
  - the id set equals the table in data-model.md;
  - every style's genre matches that table;
  - sort indexes are unique within each genre.

### Implementation for User Story 1

- [X] T015 [US1] Add the haze step to `ColorPipeline` in
  `Sources/PhotoshipCore/Styles/LUTBuilder.swift`, after split toning (research R3,
  data-model.md `Style.adjustments.haze`). With no haze, results must not change, keeping the
  original-8 references valid.
- [X] T016 [US1] Add the glow stage to `Sources/PhotoshipCore/Styles/StyleRenderer.swift`,
  after the LUT and before grain (research R3, data-model.md `Style.effects.glow`):
  - **threshold** highlights at `threshold`;
  - **blur** them with a Gaussian of `radius × 3%` of the short edge;
  - **add** the result back scaled by `amount`;
  - **crop** to the image extent.
- [X] T017 [P] [US1] Author the 5 new Portrait styles: `warm-portrait.json`,
  `bright-and-airy.json` (with glow), `moody-portrait.json`, `high-key.json` and `low-key.json`,
  in `Sources/PhotoshipCore/Resources/styles/`. Use spec FR-002 for intent and data-model.md for
  ids, genre and order.
- [X] T018 [P] [US1] Author the 6 Landscape & Nature styles: `lush-green.json`,
  `alpine-clear.json`, `desert-warm.json`, `autumn-gold.json`, `misty-morning.json` (with haze and
  glow) and `deep-ocean.json`, in `Sources/PhotoshipCore/Resources/styles/`.
- [X] T019 [P] [US1] Author the 5 Street & Urban styles: `street-grit.json`, `urban-teal.json`,
  `concrete.json`, `neon-night.json` (with glow) and `rainy-city.json`, in
  `Sources/PhotoshipCore/Resources/styles/`.
- [X] T020 [P] [US1] Author the 4 new Light & Time of Day styles: `blue-hour.json`,
  `sunset-glow.json`, `midday-crisp.json` and `overcast-soft.json` (with haze), in
  `Sources/PhotoshipCore/Resources/styles/`.
- [X] T021 [P] [US1] Author the 5 Cinematic styles: `teal-and-orange.json`, `noir-film.json`
  (monochrome), `silver-wash.json`, `muted-epic.json` and `night-drive.json`, in
  `Sources/PhotoshipCore/Resources/styles/`.
- [X] T022 [P] [US1] Author the 5 new Vintage & Film Era styles: `faded-print.json`,
  `seventies-warm.json`, `instant-print.json`, `cross-process.json` and `expired-film.json`, in
  `Sources/PhotoshipCore/Resources/styles/`. They must not copy any film-stock recipe
  (Constitution style-naming rule).
- [X] T023 [P] [US1] Author the 4 new Black & White styles: `high-contrast-bw.json`,
  `soft-gray.json`, `silver-tone.json` and `cyanotype.json` (all monochrome, toned by split
  toning), in `Sources/PhotoshipCore/Resources/styles/`.
- [X] T024 [P] [US1] Author the 4 Food & Product styles: `fresh-food.json`, `rustic-table.json`,
  `clean-product.json` and `cafe-warm.json`, in `Sources/PhotoshipCore/Resources/styles/`.
- [X] T025 [P] [US1] Author the 3 Wedding & Events styles: `romantic-pastel.json` (with glow),
  `ivory-elegance.json` and `celebration.json`, in `Sources/PhotoshipCore/Resources/styles/`.
- [X] T026 [P] [US1] Author the 4 Travel & Seasons styles: `tropical.json`, `winter-frost.json`,
  `spring-bloom.json` and `harvest.json`, in `Sources/PhotoshipCore/Resources/styles/`.
- [X] T027 [P] [US1] Author the 3 new Matte & Minimal styles: `warm-matte.json`,
  `pastel-matte.json` and `clean-minimal.json`, in `Sources/PhotoshipCore/Resources/styles/`.
- [X] T028 [US1] Generate and review the references.
  1. Run `PHOTOSHIP_UPDATE_REFERENCES=1 swift test --filter "StyleRendererTests/matchesReferenceImage"`.
  2. Render a contact sheet with `scripts/style-sheet.swift`.
  3. Tune any style that misses its FR-002 intent or fails T013 distinctness, and regenerate.
  4. Before committing, confirm the original 8 reference folders under
     `Tests/PhotoshipCoreTests/Fixtures/references/` are unchanged in git.

  Depends on T015 to T027.
- [X] T029 [US1] Group the panel by genre in `Sources/Photoship/Styles/StylePanelView.swift`:
  - `ScrollView` + `LazyVStack(pinnedViews: .sectionHeaders)`;
  - Original first, then one section per genre with its header (data-model.md `Genre.name`,
    ordered by `Genre.order`);
  - rows unchanged, with mini-previews loaded per row by `.task` (cancelled when the row scrolls
    off screen).

  Make the per-style ⌃ badges temporarily follow the catalog's first 9; US3 replaces this with
  favorites.
- [X] T030 [US1] Extend `Sources/photoship-bench/Metrics/StyleMetrics.swift` (research R10):
  - make `style-switch` cover every catalog style;
  - add `catalog-load` (50 ms), `lut-cold` (150 ms, which clears the `LUTCache` before each
    measured render) and `panel-previews` (500 ms, 10 mini-previews at 192 px with a cold cache).

  Update [../001-photo-style-viewer/contracts/benchmark-cli.md](../001-photo-style-viewer/contracts/benchmark-cli.md)'s
  metrics table with the new ids.

**Checkpoint**: 56 styles work end to end. Distinctness, coverage, effects and reference tests
pass. The benchmark style metrics are within budget. Scenario A passes. This is the MVP.

---

## Phase 4: User Story 2 - Find a style quickly (Priority: P2)

**Goal**: Collapsible genre sections that persist, search, and genre submenus.

**Independent Test**: "warm" filters the list; "cafe" finds Café Warm; collapsed sections survive a
relaunch; the Style menu has genre submenus. This is Scenario B in [quickstart.md](quickstart.md).

### Tests for User Story 2

- [X] T031 [P] [US2] Write `Tests/PhotoshipCoreTests/Styles/StyleSearchTests.swift`
  (data-model.md `StyleSearch.query`):
  - case- and accent-insensitive matching ("CAFE" finds Café Warm);
  - multi-word AND;
  - matching on genre name ("portrait" returns every Portrait style);
  - description words ("moody");
  - an empty query returns everything in catalog order;
  - no match returns an empty list.
- [X] T032 [P] [US2] Extend `Tests/PhotoshipCoreTests/Persistence/AppSettingsTests.swift` for
  data-model.md `AppSettings.collapsedGenreIDs`: the default is empty, toggles round-trip through
  `settings.json`, duplicates collapse, and unknown ids are ignored.

### Implementation for User Story 2

- [X] T033 [P] [US2] Create `Sources/PhotoshipCore/Styles/StyleSearch.swift`: a `StyleSearch`
  matcher over a `StyleCatalog` returning `[(Genre, [Style])]` with empty genres removed
  (data-model.md `StyleSearch.query`, research R7).
- [X] T034 [P] [US2] Add `collapsedGenreIDs` to `Sources/PhotoshipCore/Persistence/AppSettings.swift`
  (data-model.md `AppSettings.collapsedGenreIDs`,
  [contracts/settings-additions.md](contracts/settings-additions.md)), with `toggleCollapsed(_:)`.
  The key is optional, so `schemaVersion` stays 1.
- [X] T035 [US2] Add to `Sources/Photoship/AppModel.swift`:
  - `styleSearchText`, which is not persisted;
  - `isCollapsed(_:)` and `toggleCollapsed(_:)`, which save settings.
- [X] T036 [US2] Update `Sources/Photoship/Styles/StylePanelView.swift`, following
  [contracts/ui-commands-delta.md](contracts/ui-commands-delta.md#style-panel-replaces-the-001-panel-list):
  - a search field under the header (clear button, and Esc clears);
  - results from `StyleSearch`;
  - a "No styles match" empty state with a Clear Search button;
  - collapsible pinned genre headers with a chevron and style count;
  - while a search is active, sections with matches always show, whatever their collapsed state.
- [X] T037 [US2] Restructure the Style menu in `Sources/Photoship/Commands/AppCommands.swift`:
  Original, then one submenu per genre in `Genre.order` (data-model.md), then Stronger and
  Weaker. Keep the existing ⌃n behavior until US3 (FR-010).

**Checkpoint**: Scenario B passes. Search tests and settings tests pass.

---

## Phase 5: User Story 3 - Keep favorite styles one keystroke away (Priority: P3)

**Goal**: Starred favorites in their own section, drag reordering, and ⌃1 to ⌃9 on the first nine.

**Independent Test**: The defaults keep ⌃1 to ⌃8 the same; starring adds to the end; dragging
reorders the shortcuts; favorites persist. This is Scenario C in [quickstart.md](quickstart.md).

### Tests for User Story 3

- [X] T038 [P] [US3] Extend `Tests/PhotoshipCoreTests/Persistence/AppSettingsTests.swift` for
  data-model.md `AppSettings.favoriteStyleIDs`:
  - the `nil` default resolves to the original 8 in the old shortcut order;
  - the first edit writes the full list;
  - add appends, remove deletes, and duplicates are ignored;
  - move reorders;
  - unknown ids are kept but skipped by `shortcutFavorites(in:)` (the first 9 known);
  - the list round-trips through `settings.json`.

### Implementation for User Story 3

- [X] T039 [P] [US3] Add favorites to `Sources/PhotoshipCore/Persistence/AppSettings.swift`
  (data-model.md `AppSettings.favoriteStyleIDs`,
  [contracts/settings-additions.md](contracts/settings-additions.md)):
  - `favoriteStyleIDs: [StyleID]?` and `static defaultFavorites`;
  - `resolvedFavorites`;
  - `toggleFavorite(_:)` and `moveFavorite(from:to:)`;
  - `shortcutFavorites(in catalog:)`.
- [X] T040 [US3] Add favorites to `Sources/Photoship/AppModel.swift`: `favorites: [Style]`
  (known ones only, in order), `isFavorite(_:)`, `toggleFavorite(_:)`, and
  `moveFavorite(fromOffsets:toOffset:)`. Each one saves settings.
- [X] T041 [US3] Create `Sources/Photoship/Styles/FavoritesSection.swift`:
  - a Favorites section with drag reordering (`.onMove` / `.draggable`, data-model.md
    `AppSettings.favoriteStyleIDs` order);
  - ⌃1 to ⌃9 badges on the first nine;
  - hidden while searching or when empty.

  Add a star toggle button to `StyleRow` in `Sources/Photoship/Styles/StylePanelView.swift`, and
  remove the temporary catalog-order ⌃ badges from T029.
- [X] T042 [US3] Add a Favorites submenu at the top of the Style menu in
  `Sources/Photoship/Commands/AppCommands.swift`, with ⌃1 to ⌃9 on
  `settings.shortcutFavorites(in:)` (FR-013). Remove every remaining per-style ⌃n shortcut from
  the genre submenus.

**Checkpoint**: Scenario C passes. All tests pass.

---

## Phase 6: Polish & Cross-Cutting Concerns

- [X] T043 [P] Add accessibility to `Sources/Photoship/Styles/StylePanelView.swift` and
  `Sources/Photoship/Styles/FavoritesSection.swift`, following
  [contracts/ui-commands-delta.md](contracts/ui-commands-delta.md#accessibility):
  - star buttons labeled "Add to Favorites" or "Remove from Favorites";
  - section headers expose their expanded state and count;
  - the search result count is announced.
- [X] T044 [P] Update `README.md` with the style count and genres, and mark the 001 Style menu
  section in `specs/001-photo-style-viewer/contracts/ui-commands.md` as superseded by
  [contracts/ui-commands-delta.md](contracts/ui-commands-delta.md).
- [X] T045 Run the full `swift run -c release photoship-bench` on the reference machine. Fix or
  justify any metric more than 10% over budget (Constitution III), and save the JSON to
  `specs/002-genre-style-library/bench-results.json`.
- [X] T046 Run `swift test` (everything passes) and confirm that `git status` shows no changes
  under the original 8 reference folders in `Tests/PhotoshipCoreTests/Fixtures/references/`.
- [ ] T047 Run manual scenarios A to C and the UI performance checks in
  `specs/002-genre-style-library/quickstart.md`, using `scripts/bundle-app.sh` and
  `build/Photoship.app`.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: no dependencies. T001 is needed by T005 and T007.
- **Foundational (Phase 2)**: blocks every story. Order: T003, T004 and T006 in parallel → T005 →
  T007 → T008 → T009 and T010 → T011.
- **US1 (Phase 3)**: after Foundational. T015 and T016 (effects) come before the styles that use
  haze or glow (T017, T018, T019, T020, T025). T028 needs every authoring task.
- **US2 (Phase 4)**: after Foundational. It works with 8 styles, but makes most sense after US1.
  T036 depends on T033 and T035.
- **US3 (Phase 5)**: after Foundational. It touches the same panel and menu files as US1 and US2,
  so run it after them.
- **Polish (Phase 6)**: after all desired stories.

### User Story Dependency Graph

```text
Setup ─► Foundational ─► US1 (MVP: 56 styles) ─► US2 (search, collapse, submenus) ─► US3 (favorites) ─► Polish
                    └─────────── US2/US3 core tasks (T031–T034, T038, T039) can start right after Foundational
```

### Shared Files (run tasks on them sequentially, in ID order)

- `Sources/Photoship/Styles/StylePanelView.swift`: T029 → T036 → T041 → T043
- `Sources/Photoship/Commands/AppCommands.swift`: T037 → T042
- `Sources/Photoship/AppModel.swift`: T035 → T040
- `Sources/PhotoshipCore/Persistence/AppSettings.swift`: T034 → T039
- `Tests/PhotoshipCoreTests/Persistence/AppSettingsTests.swift`: T032 → T038
- `Tests/PhotoshipCoreTests/Styles/StyleCatalogTests.swift`: T010 → T014

### Parallel Opportunities

- **Foundational:** T003, T004 and T006 together; then T009 alongside T010.
- **US1:** the 11 style-authoring tasks T017 to T027 are all [P], one file set per genre. Tests
  T012 to T014 can run alongside them.
- **US2:** T031 to T034 together.
- **US3:** T038 and T039 together.

---

## Parallel Example: User Story 1

```bash
# After T015 and T016, author every genre at once:
Task: "Portrait styles (T017) in Sources/PhotoshipCore/Resources/styles/"
Task: "Landscape & Nature styles (T018) in Sources/PhotoshipCore/Resources/styles/"
Task: "Street & Urban styles (T019) in Sources/PhotoshipCore/Resources/styles/"
Task: "Cinematic styles (T021) in Sources/PhotoshipCore/Resources/styles/"
Task: "StyleDistinctnessTests (T013) in Tests/PhotoshipCoreTests/Styles/StyleDistinctnessTests.swift"
```

## Parallel Example: User Story 2

```bash
Task: "StyleSearch (T033) in Sources/PhotoshipCore/Styles/StyleSearch.swift"
Task: "StyleSearchTests (T031) in Tests/PhotoshipCoreTests/Styles/StyleSearchTests.swift"
Task: "collapsedGenreIDs (T034) in Sources/PhotoshipCore/Persistence/AppSettings.swift"
```

---

## Implementation Strategy

### MVP First (User Story 1)

1. Phase 1 and Phase 2. The app is unchanged for users, and the original 8 are verified identical.
2. Phase 3: 56 styles in genre sections.
3. **Stop and validate**: run the tests, review the contact sheet, run the style benchmarks and
   Scenario A. This already delivers the request ("more styles, by genre").

### Incremental Delivery

1. US1 → the full library.
2. US2 → finding styles in it.
3. US3 → favorites and shortcuts.

Commit to `main` at each green checkpoint, following the constitution's Development Workflow.

---

## Notes

- **[P]:** the task touches different files and has no dependencies on incomplete tasks.
- **Constraints:** field constraints are defined once in [data-model.md](data-model.md); tasks
  cite `Entity.field` rather than restating them.
- **The original 8 looks are locked:** if any task changes their reference images, that is a
  regression, not something to regenerate.
