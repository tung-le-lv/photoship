# Feature Specification: Genre Style Library

**Feature Branch**: `002-genre-style-library`

**Created**: 2026-11-28

**Status**: Draft

**Input**: User description: "I need more styles. The different genres and styles of photography. As many as possible."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Choose from a large library of genre styles (Priority: P1)

The style panel offers many more looks, organized by photography genre: portrait, landscape,
street, cinematic, vintage, black and white, food, wedding, travel and more. The user opens a
photo, browses the genre they shoot, and applies a look made for that kind of photo. Every new
style works everywhere the existing styles do: preview, compare, strength, batch apply and export.

**Why this priority**: This is the request. More looks, matched to what the user photographs,
is the value.

**Independent Test**: Open the style panel on a photo. Confirm it lists at least 56 styles in 12
named genre sections. Apply one style from each genre and confirm that each one previews, can be
compared with the original, and exports.

**Acceptance Scenarios**:

1. **Given** a photo is open, **When** the user opens the style panel, **Then** the styles are shown
   in genre sections, each with a heading, in the order listed in FR-002, and each style shows its
   name, a one-line description and a mini-preview of the current photo.
2. **Given** the panel is open, **When** the user chooses any new style, **Then** the photo shows it
   as quickly as the original eight styles do.
3. **Given** a new style is applied, **When** the user holds compare, changes strength, or exports,
   **Then** these behave exactly as they do for the original styles.
4. **Given** photos already had the original eight styles applied before this feature, **When** the
   user opens that folder after upgrading, **Then** those photos keep the same styles with the
   same look, and exported file names are unchanged.
5. **Given** several photos are selected in the grid, **When** the user applies a new style,
   **Then** all of them get it, and the grid chips show the new style's name.

---

### User Story 2 - Find a style quickly (Priority: P2)

With more than 50 looks, scrolling through everything is slow. The user can collapse and expand
genre sections, and type into a search field to filter styles by name, genre, or a word from the
description (for example "warm", "film" or "moody").

**Why this priority**: The library is only usable at this size if styles can be found quickly.

**Independent Test**: Type "warm" into the style search and confirm that only matching styles
remain, still grouped by genre. Clear the search and collapse two sections, then confirm they
stay collapsed after relaunching.

**Acceptance Scenarios**:

1. **Given** the panel is open, **When** the user types "noir", **Then** only styles whose name,
   genre or description contains "noir" (ignoring case) are shown, and empty sections are hidden.
2. **Given** a search matches nothing, **When** results update, **Then** the panel says no styles
   match and offers to clear the search.
3. **Given** the user collapses a genre section, **When** they relaunch the app, **Then** that
   section is still collapsed.
4. **Given** a search is active, **When** the user clears it, **Then** the full grouped list
   returns, keeping each section's collapsed or expanded state.
5. **Given** the Style menu is open, **When** the user looks for a style, **Then** styles are
   grouped into one submenu per genre.

---

### User Story 3 - Keep favorite styles one keystroke away (Priority: P3)

The user marks the styles they use most as favorites. Favorites appear in their own section at
the top of the panel, and the first nine favorites get the ⌃1 to ⌃9 shortcuts, so the shortcuts
always point at the looks the user actually uses.

**Why this priority**: It is a convenience once the library is large. The library is useful
without it.

**Independent Test**: Mark three styles as favorites, confirm that they appear in a Favorites
section at the top in the order they were marked, and that ⌃1 applies the first of them.
Relaunch and confirm the favorites persist.

**Acceptance Scenarios**:

1. **Given** the panel is open, **When** the user marks a style as a favorite, **Then** it appears
   in a Favorites section at the top of the panel and still appears in its genre section.
2. **Given** a favorite, **When** the user unmarks it, **Then** it leaves the Favorites section.
3. **Given** five favorites, **When** the user presses ⌃1 to ⌃5, **Then** each applies the
   matching favorite to the current photo or selection, and ⌃6 to ⌃9 do nothing.
4. **Given** the user has never set favorites, **When** they first use this version, **Then** the
   original eight styles are the favorites, in their original order, so the existing ⌃1 to ⌃8
   shortcuts keep working.
5. **Given** favorites are set, **When** the user reorders them by dragging within the Favorites
   section, **Then** the shortcut numbers follow the new order.

---

### Edge Cases

- **Similar looks**: two styles that look nearly identical would waste space. Every style must be
  visibly different from every other style on the reference photos (SC-004).
- **Wide-gamut photos**: very saturated genre looks (for example Neon Night or Tropical) still
  show correct colors on Display P3 photos and export correctly to sRGB without harsh clipping
  artifacts.
- **Black-and-white photos with color styles**: color looks applied to an already black-and-white
  photo apply normally with no error, the same as Monochrome on a color photo today.
- **Removed or renamed styles in future versions**: assignments that refer to a style that no
  longer exists keep working as they do today: the photo shows as Original with a warning chip
  and the assignment is kept.
- **Very small mini-previews**: with more than 50 rows, mini-previews load for the visible rows
  first, and scrolling the panel is never blocked waiting for previews.
- **Search with an active style**: the active style stays checked when it is visible in the
  results, and filtering never changes which style is applied.
- **More than nine favorites**: only the first nine get shortcuts. The rest still appear in
  Favorites.

## Requirements *(mandatory)*

### Functional Requirements

**Library**

- **FR-001**: The system MUST provide at least 56 built-in styles, including the original 8, in the
  12 genres listed in FR-002.
- **FR-002**: Styles MUST be organized into these genres, in this order. Every style belongs to
  exactly one genre:

  | Genre | Styles | Intended looks |
  |---|---|---|
  | Everyday | Natural, Vivid | The original all-purpose looks |
  | Portrait | Soft Portrait, Warm Portrait, Bright & Airy, Moody Portrait, High-Key, Low-Key | Flattering skin; light and airy through dark and dramatic |
  | Landscape & Nature | Lush Green, Alpine Clear, Desert Warm, Autumn Gold, Misty Morning, Deep Ocean | Rich foliage, clear skies, warm earth, autumn color, soft haze, deep blues |
  | Street & Urban | Street Grit, Urban Teal, Concrete, Neon Night, Rainy City | Gritty contrast, cool city tones, muted gray, vivid night lights, wet reflections |
  | Light & Time of Day | Golden Hour, Blue Hour, Sunset Glow, Midday Crisp, Overcast Soft | Amber warmth, twilight blue, sunset pinks, crisp noon, soft cloudy light |
  | Cinematic | Teal & Orange, Noir Film, Silver Wash, Muted Epic, Night Drive | Movie-style grading: complementary tones, dark noir, low-saturation silver, dramatic desaturation, moody night |
  | Vintage & Film Era | Nostalgic, Faded Print, Seventies Warm, Instant Print, Cross Process, Expired Film | Older prints and film looks: faded, warm 70s, instant-camera, shifted colors, aged stock |
  | Black & White | Monochrome, Sepia, High-Contrast B&W, Soft Gray, Silver Tone, Cyanotype | Neutral, brown-toned, punchy, gentle, cool silver, blue-print |
  | Food & Product | Fresh Food, Rustic Table, Clean Product, Café Warm | Appetizing color, warm wood tones, neutral clean whites, cozy café |
  | Wedding & Events | Romantic Pastel, Ivory Elegance, Celebration | Soft pastels, warm ivory, lively party color |
  | Travel & Seasons | Tropical, Winter Frost, Spring Bloom, Harvest | Turquoise and lush, icy cool, fresh pastel greens and pinks, rich harvest gold |
  | Matte & Minimal | Cool Matte, Warm Matte, Pastel Matte, Clean Minimal | Flat, lifted blacks in cool, warm and pastel tints; bright, low-color minimal |

- **FR-003**: Every style MUST have an original name and an original look. Names and looks MUST NOT
  use camera manufacturer or film product trademarks, or copy published recipes (Constitution
  style-naming rule).
- **FR-004**: Every style MUST work with every existing style feature: preview, hold to compare,
  strength 0 to 100, undo and redo, batch apply, grid chips, persistence across launches, and
  export with the original metadata kept.
- **FR-005**: The original 8 styles MUST keep their identifiers and their exact current look, so
  existing assignments and exported file names are unaffected.
- **FR-006**: Looks MAY use a soft glow or atmospheric haze in addition to color, tone, grain and
  vignette, where the genre calls for it (for example Bright & Airy, Misty Morning, Romantic
  Pastel). As with grain, the preview MUST match the export.

**Finding styles**

- **FR-007**: The style panel MUST show styles in collapsible genre sections, in FR-002 order. Each
  section's collapsed state MUST persist across launches.
- **FR-008**: The style panel MUST provide a search field that filters styles by name, genre name
  and description words, ignoring case and accents, and updates as the user types.
- **FR-009**: When a search matches no styles, the panel MUST say so and offer a way to clear the
  search.
- **FR-010**: The Style menu MUST group styles into one submenu per genre, plus Original and a
  Favorites submenu.

**Favorites**

- **FR-011**: Users MUST be able to mark and unmark any style as a favorite from the panel.
  Favorites are app-wide, not per folder.
- **FR-012**: Favorites MUST appear in a Favorites section at the top of the panel, in an order the
  user can change by dragging.
- **FR-013**: The shortcuts ⌃1 to ⌃9 MUST apply the first nine favorites in order, replacing the
  fixed per-style shortcuts.
- **FR-014**: When no favorites have ever been set, the favorites MUST default to the original 8
  styles in their original order.
- **FR-015**: Favorites and collapsed sections MUST be stored with the app's own settings, never
  in photo folders, and must work offline (Constitution I and II).

**Quality**

- **FR-016**: Every style MUST pass the same automated checks as the original styles: valid
  definition, a reference look locked in by reference images, determinism, strength 0 identical
  to the original, and preview matching export.

### Key Entities *(include if feature involves data)*

- **Genre**: A named group of styles (for example Portrait). It has a name, a display order, and
  the styles that belong to it.
- **Style**: As in feature 001, plus the genre it belongs to and an order within that genre.
- **Favorites**: An ordered list of style identifiers chosen by the user, with a default of the
  original 8 styles.
- **Panel Preferences**: Which genre sections are collapsed. Stored with app settings.

## Success Criteria *(mandatory)*

### Measurable Outcomes

These times are measured on the reference computer (an Apple Silicon Mac with 8 GB of memory),
as in feature 001.

- **SC-001**: The library offers at least 56 styles across 12 genres, with at least 2 styles in
  every genre.
- **SC-002**: Switching to any style on the viewed photo updates the preview within 0.15 seconds,
  the same budget as the original styles.
- **SC-003**: Opening the style panel shows the section headings and style names immediately
  (within 0.1 seconds), and mini-previews for the visible rows appear within 0.5 seconds.
- **SC-004**: On a standard reference photo, every style differs visibly from Original and from
  every other style: an average color difference of at least 3 levels (on a 0–255 scale).
- **SC-005**: Typing a search term filters the list within 0.1 seconds of each keystroke.
- **SC-006**: App launch to a usable window takes no more than 0.3 seconds longer than with the
  original 8 styles.
- **SC-007**: In a test with 5 users, each finds and applies a named style (for example "Blue
  Hour") within 15 seconds of opening the panel.
- **SC-008**: After upgrading, every photo previously styled with one of the original 8 styles
  looks identical to before, and its export has the same file name.

## Assumptions

- **What a style is**: a style is a look applied to the whole photo (color, tone, grain, vignette,
  glow or haze). Genre styles don't include local edits such as skin smoothing, background blur,
  sky replacement, sharpening or retouching.
- **Library size**: "as many as possible" is interpreted as a curated library of 56 distinct,
  useful looks. A much larger list of near-duplicates would make choosing harder (SC-004 guards
  against duplicates). The library can keep growing in later versions; the design must not cap
  the number of styles.
- **Custom styles**: users can't create, edit or import their own styles in this feature.
- **Shortcuts**: the fixed shortcuts for the original 8 styles move to favorites. Because the
  default favorites are those same 8 styles in the same order, nothing changes for existing users
  until they edit favorites.
- **Genres are fixed**: genres and their membership are defined by the app. Users can't create
  genres or move styles between them.
- **Starting values**: the exact look of each new style is tuned during design against the
  reference images, as for feature 001. The table in FR-002 describes the intended look.
