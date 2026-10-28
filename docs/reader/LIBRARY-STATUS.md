# Saved reading library status

Base `af08d69` · branch `feat/reader-library` · started 2026-10-29 (Asia/Shanghai).

The user authorized continuation and chose local storage on this Mac, with optional Karakeep integration later. The media/Chrome stage is complete; do not repeat it. Design: [saved library](../superpowers/specs/2026-10-29-reader-library.md). Plan: [implementation tasks](../superpowers/plans/2026-10-29-reader-library.md).

Implementation and component reviews are complete. Final whole-stage review and archive delivery are next. The working `chrome-preview` app and its in-memory result remain open; no real capture was saved for testing. This stage does not install a server or use Karakeep source code.

## Implemented

- Explicit Save retains the captured text, TLDR, source references, language and timestamps. Exact duplicate saves retain one record and its original save date.
- Library searches saved titles, links, text and summaries. Opening a result validates the stored capture/citations and restores the reader without capture, browsing, transcription or Codex.
- Removal has an explicit confirmation. Failed operations preserve existing reader content; corrupt records remain on disk. Storage is bounded and uses private file permissions.
- Store commits: `495053b`, `2bd3e36` (aggregate listing limits). Native integration: `67d48d3`. Both task reviews approved specification compliance and quality after the listing-limit correction.

## Verification on 2026-10-29

| Check | Result |
| --- | --- |
| `./test-reader-library.sh` | 103 assertions passed; real temporary storage, duplicate/date retention, search, validation, permissions, capacity, concurrent saves and removal |
| `./test-reader-library-model.sh` | Six groups passed, including inference-free restore, stale completions, failure retention, shutdown, injected-controller isolation and disk round-trip |
| `./test-reader.sh`, `./test-reader-native.sh` | Passed; existing reader contracts and four native media/model groups |
| `./test-reader-shutdown.sh` | Passed with normal macOS access for process inspection; no remaining subprocesses or temporary capture files |
| `./test.sh` | 318 PASS records, exit 0; initial compilation overlapped a source edit and was discarded, then rerun on stable code |
| `./build.sh dist/library-preview` | Passed; strict/deep signature verification passed; 13 bundled media resource files match source |
| Synthetic reader renders | All 12 images inspected at the existing 470 × 650 layout, covering normal/media reader states and library empty/results/no-results/error/saved result |
| Visible synthetic preview | Search by Return, no-match state, case-insensitive match, open with language/timestamps, Command-S feedback, duplicate save, back navigation, source scrolling, removal confirmation and Cancel verified |

Visible testing used the isolated in-memory `--reader-library-preview`, fake provider and synthetic source. The removal dialog was cancelled; actual deletion and restart persistence were exercised by temporary-disk tests. No production library, account, clipboard or screen capture was used. The synthetic process was stopped after testing; the existing normal app was preserved.

## Try the preview

The new app is `dist/library-preview/Catecho.app`. Copy any unsaved result you want from the older app before quitting it. Then open the library preview normally, summarize a short passage, choose **Save**, open **Library**, and search/reopen it. Quit/reopen the app to check persistence with your own reading when ready. See [usage and storage](LIBRARY.md).

The production-folder workflow with personal content has not been exercised in this stage. No installation, Applications replacement, extension reconfiguration, push or merge was performed. Karakeep connection, synchronization, backup/export, full-book ingestion and automatic saving are not included.
