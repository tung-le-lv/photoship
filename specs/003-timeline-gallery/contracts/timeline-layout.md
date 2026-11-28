# Contract: Timeline Layout Rules

The behavior `TimelineLayout` (research R1) must have. Unit tests in
`Tests/PhotoshipCoreTests/Library/TimelineLayoutTests.swift` check each rule.

## Inputs

- **Sections:** in order, each a list of photo aspect ratios (width ÷ height). Unknown or
  unreadable photos count as 1.0.
- **Container width `W`:** the scroll view's content width, minus the scrubber gutter (40 pt)
  when the scrubber is shown.
- **Zoom level:** gives the target row height `H` and gap `g`
  ([data-model.md](../data-model.md#zoomlevel-new)).
- **Header height:** 36 pt at day level and 30 pt at Month level. There are no headers for the
  `.all` section.
- **Outer padding:** 12 pt on the left and right, 8 pt at the top, and 16 pt between sections.

## Rules

1. **Clamp:** aspect ratios are clamped to `0.4 … 4.0` (spec: panorama limits 1:2.5 and 4:1).
   Thumbnails show the clamped shape, center-cropped only beyond the limit.
2. **Greedy rows:** photos are added to the current row while
   `Σ(aspect × H) + g × (n − 1) < W_inner` (`W_inner = W − 24`).
3. **Fill:** a row that reaches or passes `W_inner` is scaled to height
   `h = (W_inner − g × (n − 1)) / Σ aspect`, so its frames span exactly `W_inner`. Rounding is
   pushed onto the last photo, so the right edge is pixel-exact.
4. **Tall-row guard:** if a single-photo row would scale to `h > 1.5 H`, it is drawn at `1.5 H`
   instead, centred. This only happens with extreme aspects at narrow widths.
5. **Last row:** a section's final row that doesn't fill `W_inner` keeps height `H` and is
   left-aligned (FR-004).
6. **Headers:** each section with a header starts with a header frame spanning `W_inner`, with
   the section's rows below it.
7. **Order:** frames follow the section order, then the photo order. Flattening the item frames
   gives the sorted photo order.
8. **Determinism:** the same inputs always give identical frames.
9. **Minimum density:** at the minimum window width (800 pt) and the Large level, rows average at
   least 2 photos for typical 3:2 photos (spec edge case "small windows").

## Pinned header (display rule)

At scroll offset `y`, the header of the section containing `y` is shown at
`max(headerFrame.minY, y)`. It is pushed up by the next section's header once that reaches it
(FR-006).

## Anchors

- **`position(at y)`:** returns the first photo whose frame intersects `y`, and the distance from
  that photo's top to `y`.
- **`offset(for position)`:** returns the content `y` that puts that photo back at the same
  distance. These two are used to keep your place across re-flows (FR-005, FR-010).
