<!--
Sync Impact Report
==================
Version change: (unversioned template) → 1.0.0
Bump rationale: initial ratification; all placeholders replaced with project-specific content.

Modified principles (template placeholder → new title):
- [PRINCIPLE_1_NAME] → I. Local-First Desktop Application
- [PRINCIPLE_2_NAME] → II. Originals Are Never Modified
- [PRINCIPLE_3_NAME] → III. Performance Budgets (NON-NEGOTIABLE)
- [PRINCIPLE_4_NAME] → IV. Styles Are Deterministic Data
- [PRINCIPLE_5_NAME] → V. Pragmatic Testing

Added sections:
- Platform & Product Constraints (was [SECTION_2_NAME])
- Development Workflow (was [SECTION_3_NAME])
- Governance (filled)

Removed sections: none

Templates requiring updates: none. Dependent templates and commands read this file at runtime.

Follow-up TODOs:
- Desktop framework and image-processing library are deliberately undecided; choose them in
  /speckit-plan and justify against Principles I and III.
- Performance budgets in Principle III assume the reference machine named there; amend
  (PATCH) if the reference machine changes.
-->

# Photoship Constitution

## Core Principles

### I. Local-First Desktop Application

Photoship is a desktop application that works on photos stored in folders on the user's own
machine.

- The user MUST be able to open any local folder and browse its photos without an account,
  sign-in, or network connection.
- Every core feature (browse, view, select, apply style, export) MUST work fully offline.
- Photos, thumbnails, and metadata MUST NOT leave the machine. Any future network feature
  (updates, sharing, telemetry) MUST be opt-in and MUST be added by amending this constitution.

**Rationale**: The product is a personal photo tool. Local files and local processing keep it
fast, private, and free of server cost.

### II. Originals Are Never Modified

Applying a style MUST NOT change the source photo.

- Source files MUST be opened read-only. The app MUST NOT overwrite, rename, move, or delete them,
  with one exception: **Move to Trash**. When the user explicitly asks, the app MAY move photos to
  the macOS Trash, and only after a confirmation. It MUST be undoable (Put Back), MUST never
  delete permanently, and MUST never overwrite a file when putting one back.
- Styled results MUST be written as new files. An export MUST NOT silently overwrite an existing
  file; a name collision MUST prompt the user or generate a unique name.
- Applying or changing a style MUST be undoable until the user exports.
- App-generated data (thumbnail cache, settings, per-photo style choices) MUST be stored outside
  the user's photo folders, in the platform's standard app-data location.

**Rationale**: Users point the app at irreplaceable photos. One destructive bug would cost more
trust than any feature can earn back.

### III. Performance Budgets (NON-NEGOTIABLE)

Photoship MUST feel instant. The budgets below are measured on the reference machine (an Apple
Silicon Mac with 8 GB RAM), using a folder of 1,000 JPEGs at 24 MP each.

| Interaction | Budget |
|---|---|
| Open folder → first screen of thumbnails visible | ≤ 1 s |
| Re-open a previously opened folder (cached thumbnails) | ≤ 300 ms |
| Scrolling the thumbnail grid | 60 fps, no visible blank tiles after 200 ms |
| Open a photo in the viewer (screen-sized image visible) | ≤ 200 ms |
| Switch style on the viewed photo (preview updated) | ≤ 150 ms |
| Export one 24 MP photo with a style applied | ≤ 2 s |
| Batch export | scales linearly; MUST use all available CPU cores |

Rules that keep the budgets achievable:

- Decoding, thumbnailing, and style processing MUST run off the UI thread. The UI thread MUST NOT
  be blocked for more than 50 ms.
- The grid MUST show downscaled thumbnails and MUST NOT decode full-resolution images.
  Thumbnails MUST be cached on disk.
- Previews MUST render at screen resolution. Full resolution is reserved for export.
- Memory MUST stay bounded on large folders. Working memory MUST NOT grow with the number of
  photos in a folder beyond per-photo metadata.
- Any change to loading, the grid, the viewer, or the style pipeline MUST be checked against
  these budgets with the project's benchmark before it lands. A regression of more than 10% on
  any budgeted interaction MUST be fixed or justified in the plan's Complexity Tracking table.

**Rationale**: Speed is the product. Browsing and comparing styles is only enjoyable if every
action responds immediately.

### IV. Styles Are Deterministic Data

Styles such as Vivid or Nostalgic are inspired by film-simulation looks. They are defined as data,
not as hand-written code paths.

- Each style MUST be a declarative definition (for example tone curve, color matrix, saturation,
  grain, or a 3D LUT) loaded by a single shared processing pipeline.
- The pipeline MUST be deterministic: the same source photo and the same style definition MUST
  produce the same output.
- The preview and the export MUST use the same pipeline and the same style definition, so the
  exported file matches what the user saw, differing only in resolution.
- Adding a new style MUST NOT require changes to pipeline code unless it introduces a new kind of
  adjustment.

**Rationale**: Styles as data keep the look consistent between preview and export, let styles be
tested with reference images, and make adding new looks cheap.

### V. Pragmatic Testing

Tests go where defects are costly or hard to see. Coverage targets are not a goal.

- Tests are REQUIRED for:
  - the style pipeline and every built-in style: reference-image tests comparing output against
    stored expected images within a stated tolerance;
  - file handling: folder scanning, supported formats, read-only access to originals, and export
    naming and collision behavior (Principle II);
  - every bug fix in the areas above: a regression test that fails before the fix.
- Tests are OPTIONAL for UI layout, styling, and thin glue code. Verify these manually by running
  the app.
- Performance budgets (Principle III) are verified by a runnable benchmark, not by unit tests.

**Rationale**: As a solo project, photoship gets the most value from testing the parts where a
silent bug would corrupt output or lose data, and from not spending effort on tests that only
restate the UI.

## Platform & Product Constraints

- **Form factor**: native-feeling desktop application. macOS on Apple Silicon is the primary and
  required target. Windows and Linux support is desirable but optional. The framework chosen in
  `/speckit-plan` MUST NOT rule them out without a recorded justification.
- **Technology choice**: the desktop framework and image-processing libraries are chosen per plan.
  They MUST be justified against Principle I (offline, local) and Principle III (performance).
  A web-only or server-backed architecture does not satisfy Principle I.
- **Formats**: the set of supported input and export formats is defined in feature specs. Every
  supported input format MUST meet the Principle III budgets, or the spec MUST state an exception.
- **Color correctness**: embedded color profiles MUST be respected on input. Exports MUST embed a
  color profile, sRGB by default.
- **Metadata**: exports MUST preserve the source photo's EXIF metadata by default. Any option to
  strip metadata (for example GPS location) MUST be explicit.
- **Style naming**: built-in styles MUST use original names and original parameter sets. They MUST
  NOT use camera-manufacturer trademarks or film-simulation names (for example Fujifilm's) or
  copy their published recipes.

## Development Workflow

- **Solo, trunk-based**: changes are committed directly to `main`. No pull-request review is
  required.
- **Commit gate**: before pushing to `main`, the app MUST build and all required tests
  (Principle V) MUST pass locally. If CI is configured, it runs after the push; a failing `main`
  MUST be fixed or reverted before new feature work continues.
- **Performance gate**: changes in the areas listed in Principle III MUST be benchmarked before
  they are committed. Note results in the commit message when a budgeted number moves.
- **Feature flow**: new features follow Spec Kit: `/speckit-specify` → `/speckit-plan` →
  `/speckit-tasks` → `/speckit-implement`. Small fixes and refactors can skip the flow but remain
  bound by this constitution.

## Governance

- This constitution supersedes other project practices and guidance. If a spec, plan, or task
  conflicts with it, the constitution wins until it is amended.
- **Compliance review**: every `/speckit-plan` run MUST complete its Constitution Check against
  these principles. Any violation MUST be recorded and justified in the plan's Complexity Tracking
  table, or the design MUST change.
- **Amendments**: amend by editing this file, with a Sync Impact Report summarizing the change and
  an updated version and Last Amended date. Amendments are committed to `main` as their own commit.
- **Versioning** (semantic):
  - MAJOR: a principle is removed or redefined in a backward-incompatible way.
  - MINOR: a principle or section is added, or guidance is materially expanded.
  - PATCH: clarifications, wording, typo fixes, or budget re-baselining that doesn't change intent.

**Version**: 1.1.0 | **Ratified**: 2026-11-28 | **Last Amended**: 2026-11-29
