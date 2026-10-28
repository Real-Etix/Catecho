# Catecho saved reading library

## Authorization and sequence

The user asked to continue the established plan after video/audio acceptance and chose: “No—start with storage on this Mac, with optional Karakeep connection later.” This stage adds explicit local persistence to the existing reader. Base `af08d69`; use the existing isolated checkout on `feat/reader-library`. Preserve `dist/chrome-preview`; build this stage separately into `dist/library-preview`.

## Experience

Completed summaries gain **Save**. A **Library** button opens a searchable list in the existing reader panel. Rows show title, saved date, capture type and a short TLDR preview. Selecting a row restores its exact source passages, summary, output-language choice and existing video timestamp links without extraction, browsing or a Codex call. The existing Retry/language actions remain explicit ways to request a new summary. Returning from Library preserves the current reader result.

Saving is manual; it is not enabled automatically for new captures. Save stores normalized captured text, source URL, capture kind, title, validated summary/citations, requested output language and save time. It stores no original media, screenshots, credentials or absolute local media paths. Repeatedly saving the same content/summary/language returns the existing item without changing its date. Different summaries or language choices remain distinct items.

Search matches title, URL, captured text, TLDR and key points using case/diacritic-insensitive substring matching, including Chinese. An empty query shows newest first. Empty-library, no-results, loading, saved and error states are explicit. Removing an item requires a product confirmation dialog explaining that it removes the saved text and summary from this Mac, without deleting the original source. Never remove items automatically.

Use the existing cream/ink/sage native style and 470 × 650 reader panel. Keep controls keyboard accessible, readable and within the panel. Capture/inference controls and saved-item opening are disabled while inference is busy. Library disk operations run off the main actor; stale search/save callbacks cannot replace a newer selection or reopen a dismissed view.

## Storage and contracts

Use a small original Foundation/CryptoKit adapter behind `ReaderLibraryStoring`. This stage does not install, copy or claim reuse of Karakeep server code. The API boundary permits a later Karakeep adapter; no server URL or credential UI is needed now. Default location is `~/Library/Application Support/CatechoReader/Library`. Tests inject temporary locations; previews never open the real library.

Each record is a schema-version-1 JSON file named by a lowercase SHA-256 ID, derived from sorted-key JSON encoding of the normalized capture, summary and language (excluding save time). Payload includes schemaVersion, id, savedAt, language, capture and summary. On read, validate the filename/ID, schema, date, allowed language, size, capture, citation references and recomputed content identity before display. All source material remains untrusted text.

Limits: 500 saved records, 64 MiB aggregate record bytes, 1 MiB per record, title 4,096 UTF-8 bytes, URL 8,192 UTF-8 bytes, existing capture text limit 80,000 UTF-8 bytes, existing summary/citation limits unchanged. Allow injected smaller count/aggregate limits in storage tests. Reject over-capacity saves with guidance to remove saved items; never evict or truncate. Bound directory enumeration and individual reads. Malformed records are preserved, omitted from results and reported as an unreadable count; they still count toward storage limits. Unknown schema versions are not migrated or overwritten.

Create the library lazily on the first Save. A missing library lists as empty. Use owned mode-0700 directories, mode-0600 files, atomic publication and a bounded lock for mutations. Reject symlink/hardlink records and unsafe roots; do not follow paths supplied by record content. Scope all deletion to a validated library ID. Protect concurrent saves from duplicates and capacity races; an interrupted write must not damage existing records. Do not log captured text. Read-only reopening must not rewrite saved files.

## Verification and delivery

Use synthetic English/Chinese captures and timestamped transcripts. Verify persistence across store recreation, idempotent save, language variants, search, sorting, byte/count bounds, corruption/unknown schemas, source/citation integrity, unsafe paths, concurrent saves, atomic-failure behavior and removal. Model tests must prove reopening invokes neither Codex nor media extraction, restores the saved language, clears stale media retry and rejects invalid saved data without replacing the current document.

Review store and native integration separately, then review the whole stage. Run affected reader/model/shutdown suites and existing application regression checks, build/sign the separate preview, render and inspect synthetic library states, and package it separately. Do not replace Applications, publish, push or merge. Do not persist the user's currently visible real summary merely to test saving; leave that working preview available until the new stage is verified.

## Deferred integration

Karakeep offers text/link bookmarks and search through its REST API; its documented deployment uses a server. A future adapter needs an explicit destination and credential setup. This user chose local storage first. Full-book research, import/export, tags, automatic saving, synchronization and background ingestion remain separate stages.

References checked 2026-10-29: [create bookmark](https://docs.karakeep.com/api/create-bookmark/), [search bookmarks](https://docs.karakeep.com/api/search-bookmarks/), [server setup](https://docs.karakeep.com/installation/docker/).
