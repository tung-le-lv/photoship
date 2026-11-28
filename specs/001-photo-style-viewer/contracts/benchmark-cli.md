# Contract: `photoship-bench` CLI

A headless performance harness required by Constitution III. It measures the core-level budgets
with the same `PhotoshipCore` code the app uses. UI-only budgets (scroll fps, first screen
painted) are checked by hand as described in [quickstart.md](../quickstart.md).

## Usage

```text
swift run -c release photoship-bench [--generate [--count <n>]] [--folder <path>] [--runs <n>] [--json <path>] [--only <metric,...>]
```

| Option | Default | Meaning |
|---|---|---|
| `--generate` | off | Create the 1,000 × 24 MP synthetic JPEG folder in `~/Library/Caches/photoship-bench/folder-1000/` if it doesn't exist. 50 distinct files are written; the other 950 are APFS clones. Each is a separate file that the app reads independently, but they share disk blocks, so the folder uses about 300 MB instead of about 8 GB |
| `--count <n>` | 1000 | With `--generate`: how many photos (for example 10000 for the timeline checks), written to `folder-<n>/`. Photos carry no EXIF capture date; each file's modification date (which the app uses for undated photos) is spread over 4 years, and setting it changes metadata only, so clones stay nearly free on disk |
| `--folder <path>` | the generated folder | Benchmark against any folder instead. The folder is only read |
| `--runs <n>` | 5 | Runs per metric. The reported value is the median |
| `--json <path>` | none | Also write the results as JSON |
| `--only` | all | Comma-separated metric IDs |

## Metrics and budgets

| ID | Measures | Budget | Spec |
|---|---|---|---|
| `scan-cold` | Scan folder, read metadata, sort, decode the first 40 thumbnails, with all caches cleared | ≤ 1000 ms | SC-001 |
| `scan-warm` | The same with the metadata index and thumbnail cache warm | ≤ 300 ms | SC-001 |
| `viewer-open` | Downsampled decode of one photo to 3024×1964 | ≤ 200 ms | SC-003 |
| `style-switch` | Render a 3024×1964 preview with each style in turn (all catalog styles, LUTs warm); worst style reported | ≤ 150 ms | SC-004; 002 SC-002 |
| `catalog-load` | Parse and validate every style file and genres.json, with no LUTs built | ≤ 50 ms | 002 SC-006, Constitution III |
| `lut-cold` | First render of a style whose LUT isn't cached (3024×1964 preview); worst of 11 styles | ≤ 150 ms | 002 SC-002 |
| `timeline-layout` | Group and lay out 10,000 synthetic photos (mixed shapes, 400 days) at 1,400 pt for each zoom level; worst reported | ≤ 16 ms | 003 SC-003, research R9 |
| `panel-previews` | 10 mini-previews at 192 px from a thumbnail, LUTs cold, rendered in parallel | ≤ 500 ms | 002 SC-003 |
| `strength-drag` | Re-render the preview at 10 strengths in sequence; per-frame median | ≤ 33 ms | US4 |
| `export-single` | Full-resolution render, encode, and commit of one 24 MP photo | ≤ 2000 ms | SC-005 |
| `export-100` | Batch export of 100 photos with mixed styles | ≤ 60000 ms | SC-005 |
| `memory-peak` | Peak resident memory across `scan-cold` with all 1,000 thumbnails requested | ≤ 1.5 GB | Constitution III |

Exports are written to a temporary directory that is deleted afterwards.

## Output

A table is printed to stdout:

```text
metric          median    budget    status
scan-cold        612 ms   1000 ms   ok
style-switch     188 ms    150 ms   FAIL (+25%)
```

- **JSON**: `{ "machine": {...}, "date": "...", "results": [{ "id", "medianMs", "budgetMs", "status" }] }`
- **Exit code**:
  - `0`: every metric is within its budget, or over by 10% or less (`warn`).
  - `1`: any metric is over by more than 10% (`FAIL`), which is the Constitution III blocking
    threshold.
  - `2`: a usage or environment error.
- **Machine check**: the machine model, memory, and OS are printed with the results. If the
  machine is not the reference machine (an Apple Silicon Mac with 8 GB), a notice says the
  budgets are indicative only.
