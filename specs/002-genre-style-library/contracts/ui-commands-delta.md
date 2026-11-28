# Contract: UI Changes for the Genre Style Library

Changes to [feature 001's UI contract](../../001-photo-style-viewer/contracts/ui-commands.md).
Anything not mentioned here is unchanged.

## Style menu (replaces the 001 Style menu)

| Item | Shortcut | Enabled when |
|---|---|---|
| Clear Style (remove style; was "Original") | ⌘⌫ | The target has a style |
| Favorites ▸ *first nine known favorites* | ⌃1 … ⌃9 | A target exists |
| Favorites ▸ *further favorites* | — | A target exists |
| *Genre* ▸ *style names, in sortIndex order*: one submenu per genre, in genre order | — | A target exists |
| Stronger / Weaker | ⌘] / ⌘[ | The target has a style |

The fixed per-style shortcuts from 001 (⌃1 to ⌃8 on specific styles) are replaced by the favorite
shortcuts. With default favorites they map to the same 8 styles in the same order.

## Style panel (replaces the 001 panel list)

From top to bottom:

1. **Header**: "Styles", plus the target name, "N photos", or "N photos · Multiple".
2. **Search field**: placeholder "Search styles". It filters as you type (FR-008). The clear button
   or Esc empties it. With no results the list shows "No styles match “query”" and a
   **Clear Search** button (FR-009).
3. **Original** row: always shown, unless a search is active and doesn't match "original".
4. **Favorites** section: the user's favorites in order, with ⌃n badges on the first nine.
   - Drag a row to reorder (FR-012).
   - This section can't be collapsed.
   - It is hidden when there are no favorites, and while a search is active.
5. **Genre sections**, in genre order. Each has a pinned header showing the genre name, a style
   count and a disclosure chevron. Clicking the header collapses or expands it (FR-007).
   - Each row shows a mini-preview, the name, the description, a checkmark when active, and a
     **star** button that marks or unmarks it as a favorite (FR-011).
6. **Footer** (unchanged): strength slider and Hold to Compare.

**Behavior**:
- Applying a style from any section, including Favorites, works exactly as in 001: one undo step,
  and it applies to the viewed photo or the whole selection.
- Searching or collapsing never changes the applied style.
- Mini-previews load only for rows on screen and are cancelled when a row scrolls away (SC-003).

## Accessibility

- **Star button:** labeled "Add to Favorites" or "Remove from Favorites".
- **Section headers:** expose their expanded state and the style count.
- **Search results:** the result count is announced ("12 styles").
