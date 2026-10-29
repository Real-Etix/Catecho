# Book reading stage status

Started 2026-10-29 (Asia/Shanghai). Base `1a804bf`; branch `feat/reader-books`, using the existing isolated checkout. Implementation and final app acceptance have passed; whole-stage review and packaging are in progress.

## Accepted scope

The user accepted Save and Library, requested the next stage, then approved Native Catecho books on 2026-10-29. The [approved design](../superpowers/specs/2026-10-29-reader-books-design.md) replaces the originally mentioned full Open Notebook server with local PDF/EPUB extraction, the existing Codex backend and explicit local book saving. Optional Karakeep connection, notebook chat, OCR and cross-book search remain deferred. Do not restart completed library/media work.

## Completed components

| Task | Revision and review | Evidence |
| --- | --- | --- |
| 1. Source map and extraction | `442a258`, corrected in `3bbe4e7`; spec and quality approved | 11 extraction groups; affected library-model 7 groups and shutdown 2 groups; all 25 upstream hashes verified |
| 2. Hierarchical summaries | `ad716c2`, corrected in `472b7a6`; spec and quality approved | Focused summary, existing reader, native and library-model checks passed; real synthetic Codex smoke passed |
| 3. Private book store | `958be69`; spec and quality approved | 169 book-store assertions, 103 existing-library assertions and library-model suite passed |
| 4. Native Book workflow | `7de1f93`, corrected in `1cf0097`; spec and quality approved | Book model 11 groups, library model 7 groups, existing native 4 groups, graceful shutdown and process cleanup passed |

Extraction uses PDFKit and pinned ZIPFoundation 0.9.20. It retains physical pages, differing printed labels, EPUB spine order and code whitespace. Corrections cover formatted OPF whitespace and CSS visibility overrides. Unsupported conditional CSS/markup fails explicitly. The helper has bounded input/output and owned cancellation cleanup. Production Main dispatch belongs to Task 4.

Summaries preserve exact source coverage and citations through serial section/reduction requests. Same-session retries reuse compatible notes; changed scope/language/document invalidates them. The estimate is a conservative upper bound of `2 × leaf chunks − 1`, so at most 128 leaf chunks are admitted under the 256-request ceiling. Actual reduction often uses fewer calls. Correction `472b7a6` preserves whitespace-only split code blocks while rejecting wholly unreadable selections at preflight.

Root live smoke at `ad716c2` used two small generated English/Chinese algorithm sections, made three real restricted Codex requests and validated complete coverage and original citations in the combined overview; exit 0. No personal book or saved reading was used. Transport is unchanged by the subsequent whitespace correction. This proves backend execution, not native UI acceptance.

## Current work and acceptance remaining

Task 3 is accepted: private local book records reuse the existing file boundary while preserving saved readings. Task 4 is accepted, including guarded capture/reading admission, retained PDF range drafts and cached document observation. Root has completed aggregate checks, the signed `dist/books-preview` build, render inspection and synthetic UI acceptance. Whole-stage review and the separate archive remain. Follow the [task plan](../superpowers/plans/2026-10-29-reader-books.md).

Keep `dist/library-preview` and the user's running normal app intact. Use generated fixtures and injected temporary/in-memory stores; do not read personal books or saved readings for acceptance. No push, merge or Applications replacement is part of delivery.

## Aggregate verification

Root `./test.sh` exited 0 with 318 PASS records. A recorded fingerprint confirms every Core file and the Radio/App inputs used by that suite stayed unchanged from the reviewed Task 3 source while native book work proceeded in separate files. Native book behavior and final build/visual acceptance also passed as recorded below.

## Known verification limit

`swift package dump-package` fails linking the manifest on this machine; the same failure was reproduced with the unchanged baseline. Manifest type-check and custom static-module compilation pass. The custom release-style native app build passes; no successful SwiftPM build is claimed.

The [book guide](BOOKS.md) describes the implemented workflow; final artifact acceptance is recorded here. Upstream research and alternatives live in the design; ZIPFoundation provenance is recorded with the vendored source. Open Notebook was researched, not copied, installed or integrated.

## Native acceptance and keyboard check

Initial source builds rendered 12 synthetic book states, all inspected. The visible synthetic preview verified PDF/EPUB import, no automatic AI on scope/language change, Chinese summaries and original references, Command-S, Book search with Command-A/V, saved reopening, removal/cancellation, partial saving/retry and fresh-summary guidance when reopening saved partials. PDF Command-A/V selected physical page 2 and the summary cited only passage 2. Cancelling a slow synthetic job retained its completed first section. The owned preview quit cleanly; the user's normal app was not quit. Final build at `1cf0097` plus the version update to 0.11.0/build28 passes with matching source fingerprints and strict/deep codesign verification. All 25 upstream source hashes and 17 bundled resource/source comparisons pass, with no Python caches bundled. The final 12 Book and 12 existing Reader renders were inspected. In the final visible app, PDF pages2–2 and citation2 survive Library reopening even after changing the active scope to All. Command-Q exited the owned preview cleanly.

The extra existing video-link modal keyboard test fails the same 11 responder assertions against both current and unchanged pre-task code under normal AppKit access. No passing result is claimed for that fixture. The reused editing-menu body is unchanged; direct visible Book search and PDF range Command-A/V, and Command-S, passed. This is separate from the required book/native/shutdown suites, which pass.
