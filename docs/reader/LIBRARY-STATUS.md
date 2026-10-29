# Saved reading library status

Base `af08d69` · branch `feat/reader-library` · started 2026-10-29 (Asia/Shanghai).

The user authorized continuation and chose local storage on this Mac, with optional Karakeep integration later. The media/Chrome stage is complete; do not repeat it. Design: [saved library](../superpowers/specs/2026-10-29-reader-library.md). Plan: [implementation tasks](../superpowers/plans/2026-10-29-reader-library.md).

Implementation, component reviews, whole-stage review and preview delivery are complete. The final Save-feedback correction is `c0f8fb0`: a new reading, Retry or language change no longer inherits an earlier result's success message. Re-review approved specification compliance and quality, with no remaining actionable findings. During development, the prior app and its unsaved result were preserved. This stage does not install a server or use Karakeep source code.

## User acceptance and handoff

On 2026-10-29, at the user's explicit request, the old `chrome-preview` app was quit through its native Quit menu and `dist/library-preview/Catecho.app` was opened. Process inspection confirmed it was the only running Catecho; Context Reader displayed the new Library control. The user subsequently reported: “Save and Library are working.” Record this as user-reported acceptance of those features, without inferring unreported restart/removal checks. The user requested continuation to the next planned stage; see [book-stage status](BOOKS-STATUS.md). Preserve this working preview while developing the book stage.

## Implemented

- Explicit Save retains the captured text, TLDR, source references, language and timestamps. Exact duplicate saves retain one record and its original save date.
- Library searches saved titles, links, text and summaries. Opening a result validates the stored capture/citations and restores the reader without capture, browsing, transcription or Codex.
- Removal has an explicit confirmation. Failed operations preserve existing reader content; corrupt records remain on disk. Storage is bounded and uses private file permissions.
- Store commits: `495053b`, `2bd3e36` (aggregate listing limits). Native integration: `67d48d3`. Both task reviews approved specification compliance and quality after the listing-limit correction.

## Verification on 2026-10-29

| Check | Result |
| --- | --- |
| `./test-reader-library.sh` | 103 assertions passed; real temporary storage, duplicate/date retention, search, validation, permissions, capacity, concurrent saves and removal |
| `./test-reader-library-model.sh` | Seven groups passed after the final correction, including inference-free restore, Save feedback ownership, stale completions, failure retention, shutdown, injected-controller isolation and disk round-trip |
| `./test-reader.sh`, `./test-reader-native.sh` | Passed; existing reader contracts and four native media/model groups |
| `./test-reader-shutdown.sh` | Passed with normal macOS access for process inspection; no remaining subprocesses or temporary capture files |
| `./test.sh` | 318 PASS records, exit 0; initial compilation overlapped a source edit and was discarded, then rerun on stable code |
| `./build.sh dist/library-preview` | Rebuilt at `c0f8fb0`; strict/deep signature verification passed; 13 bundled media resource files match source |
| Synthetic reader renders | All 12 images inspected at the existing 470 × 650 layout, covering normal/media reader states and library empty/results/no-results/error/saved result; all 12 regenerated after the final fix and changed saved-result state inspected again |
| Visible synthetic preview | Search by Return, no-match state, case-insensitive match, open with language/timestamps, Command-S feedback, duplicate save, back navigation, source scrolling, removal confirmation and Cancel verified; rebuilt preview also verified Save → fake Retry clears success → Library reopens the unchanged stored result |

Visible testing used the isolated in-memory `--reader-library-preview`, fake provider and synthetic source. The removal dialog was cancelled; actual deletion and restart persistence were exercised by temporary-disk tests. No production library, account, clipboard or screen capture was used. The synthetic process was stopped after testing; the existing normal app was preserved.

Final review initially found stale Save feedback. The focused regression failed before the correction, then the seven-group library-model and four-group native suites passed. The existing generation guard is now a published reader revision; Save retains its snapshot, while reader success feedback applies only to that revision. A suspected synthetic-render issue during root inspection was ruled out by reading the complete render loops and running all 12 states; no speculative code change was made.

## Try the preview

The new app is `dist/library-preview/Catecho.app`. Copy any unsaved result you want from the older app before quitting it. Then open the library preview normally, summarize a short passage, choose **Save**, open **Library**, and search/reopen it. Quit/reopen the app to check persistence with your own reading when ready. See [usage and storage](LIBRARY.md).

Packaged app: `../Catecho-Library-Reader.zip` (relative to the repository root). ZIP integrity passed. SHA-256: `fad558d5c3962fe8ffbef5ce7d9f9c41e63054b708c138f8a0cb846bc50943b0`.

Automated verification did not use the production folder or personal content; the later user acceptance is recorded above. No installation, Applications replacement, extension reconfiguration, push or merge was performed. Karakeep connection, synchronization, backup/export, full-book ingestion and automatic saving are not included.
