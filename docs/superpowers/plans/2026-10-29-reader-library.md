# Catecho Saved Reading Library Implementation Plan

> **For agentic workers:** Use subagent-driven-development task by task. The user authorized local storage first while continuing the established plan. Keep reports in `.superpowers/sdd/library-*`; durable state belongs in `docs/reader/LIBRARY-STATUS.md`. Execute without repeating completed media work or routine permission questions.

**Goal:** Save, search, reopen and explicitly remove validated reader results on this Mac.

**Architecture:** A bounded actor-backed file store implements `ReaderLibraryStoring`. A separate main-actor library model coordinates disk operations. Native library views restore the existing reader directly; reopening never invokes inference.

**Tech Stack:** Swift/Foundation/CryptoKit, SwiftUI/AppKit; no new installed dependencies or server.

## Global Constraints

- Apple Silicon, macOS 14+; preserve radio, media/browser capture, bundle identity and graceful shutdown.
- Explicit Save only. Reopening uses saved data without extraction, browsing or Codex. Removal requires a product confirmation dialog; never evict automatically.
- Default library `~/Library/Application Support/CatechoReader/Library`; tests and previews use synthetic data and temporary roots only.
- Maximum 500 records, 64 MiB aggregate, 1 MiB per record, title 4,096 UTF-8 bytes, URL 8,192 UTF-8 bytes; existing 80,000-byte capture and summary/citation limits unchanged.
- Schema 1; lowercase SHA-256 identity over normalized capture, summary and language, excluding date. Preserve source passages, output language and timestamps exactly.
- Private owned 0700 directories/0600 files; atomic publication, bounded mutation lock, bounded reads/enumeration; reject symlink/hardlink records and unsafe roots. Corrupt/unknown-schema records stay on disk and count toward limits.
- Source content is untrusted text. No real source text, summaries, cookies or credentials in Git/logs/agent reports.
- Keep `dist/chrome-preview` intact; build/package `dist/library-preview`. No installation, server startup, push, merge or Applications replacement.

### Task 1: Validated saved records and durable local store

Own new `Sources/Core/ReaderLibrary.swift`, `Sources/Core/ReaderLibraryStore.swift`, `Tests/ReaderLibrary/main.swift`, `test-reader-library.sh`. Do not change app files or docs.

Interfaces (the exact public-to-module surface used by Task 2):
```swift
struct ReaderLibraryItem: Codable, Sendable, Identifiable {
    let schemaVersion: Int
    let id: String
    let savedAt: Date
    let language: String
    let capture: ReaderCapture
    let summary: ReaderSummary
    init(capture: ReaderCapture, summary: ReaderSummary, language: String, savedAt: Date = Date()) throws
    func validated() throws -> ReaderLibraryItem
}
struct ReaderLibraryListing: Sendable {
    let items: [ReaderLibraryItem]
    let unreadableCount: Int
}
protocol ReaderLibraryStoring: Sendable {
    func save(capture: ReaderCapture, summary: ReaderSummary, language: String) async throws -> ReaderLibraryItem
    func list(query: String) async throws -> ReaderLibraryListing
    func remove(id: String) async throws
}
actor ReaderLibraryStore: ReaderLibraryStoring {
    init(root: URL, maximumItems: Int = 500, maximumBytes: Int = 64 * 1024 * 1024)
}
```

- [x] Read the design/global constraints and root guide. Create a standalone async test harness using real temporary storage. Start with a round-trip/reopen failure before implementation:
```swift
let capture = ReaderCapture(schemaVersion: 1, kind: .transcript, title: "Synthetic · captions", text: "[00:00:01–00:00:03] 二分查找 halves the search space.", sourceURL: "https://www.bilibili.com/en/video/BV1xx411c7mD?p=2")
let summary = ReaderSummary(tldr: "Halve the search space.", points: [.init(text: "Repeatedly halve the remaining range.", sourceIDs: [1])])
let store = ReaderLibraryStore(root: root)
let item = try await store.save(capture: capture, summary: summary, language: "en")
let reopened = try await ReaderLibraryStore(root: root).list(query: "二分查找")
precondition(reopened.items.count == 1 && reopened.items[0].id == item.id)
precondition(reopened.items[0].capture.text == capture.text)
```
- [x] Implement the record contract: normalize/validate capture; validate summary against reconstructed document; allow languages `source`, `en`, `zh-Hans`, `zh-Hant`; encode a private content-identity struct with JSONEncoder `.sortedKeys`, SHA256 its bytes, and serialize record including save date. Decode then validate/recompute identity on every load. Reject nonfinite dates, malformed IDs, schema mismatch and oversized metadata/record before use. Do not change existing capture normalization or passage numbering.
- [x] Implement the actor store using lazy private root creation and fixed validated filenames. Use a private lock file with ownership/regularity checks and a short bounded nonblocking lock acquisition loop for mutations. Keep file operations relative to a verified directory descriptor where possible. Read bounded regular owned single-link files without following symlinks. Publish a 0600 temporary file atomically, clean it on failure, and leave existing records intact. Duplicate Save returns the existing validated record/date. Count malformed record files and their sizes toward limits. Ignore and preserve unrelated filenames; cap enumeration at 2,000 entries and fail without deletion if exceeded. Never replace unknown-schema/corrupt files at an existing content ID.
- [x] Implement newest-first listing with ID as stable tie-breaker, matching query via `range(of:options:[.caseInsensitive,.diacriticInsensitive])` over title, source URL, capture text, TLDR and point text. A missing directory returns empty without creating it. Report unreadable entries independently of search. Remove only a validated hash-named owned regular single-link record; missing ID is idempotent. No raw filesystem/provider strings in user-facing errors.
- [x] Add focused tests for exact duplicate/date retention, output language variants, Chinese/diacritic search, sort order, source/citation round-trip, invalid references/languages/metadata, corrupt and unknown schemas retained, ID/content mismatch, count/byte limits using small injected caps, root/record symlinks and hardlinks, traversal rejection, concurrent saves, failed publication preserving prior records, and remove/reopen. Check 0700/0600 modes. No network or real library access.
- [x] `test-reader-library.sh` sources `toolchain.sh` and compiles ReaderContent.swift, ReaderMedia.swift, ReaderLibrary.swift, ReaderLibraryStore.swift and Tests/ReaderLibrary/main.swift with `swiftc "${RADIO_FLAGS[@]}" -parse-as-library`; run it and `./test-reader.sh`. Self-review and commit only owned files. Report RED/GREEN commands/results and commit to `.superpowers/sdd/library-task-1-report.md`.

### Task 2: Native Save/Library workflow and safe restoration

Own new `Sources/App/ReaderLibraryModel.swift`, `Sources/App/ReaderLibraryView.swift`, `Tests/ReaderLibraryModel/main.swift`, `test-reader-library-model.sh`; modify `ReaderModel.swift`, `ReaderView.swift`, `ReaderController.swift`, `Main.swift`, and affected native test scripts only where compilation requires it. Do not edit Task 1 files or global docs without root coordination.

Consumes Task 1 interfaces above. Add this non-inference entry point to ReaderModel:
```swift
func restore(capture: ReaderCapture, summary: ReaderSummary, language: String) throws
```
Validate capture/document, summary and allowed language before cancelling or replacing current state. On success cancel old generation, clear mediaRetry/error, assign document/summary/language, leave isBusy/isPreparingMedia false. Do not call accept(), retry(), changeLanguage() or any provider from restoration.

- [x] Add failing model tests for saving the completed snapshot, reopening without provider/media calls, preserving passages/timestamps/language, clearing old media retry, invalid restoration preserving current document, search completion arriving out of order, failed save/remove retaining existing results, and shutdown cancellation/awaiting pending library work. Use a synthetic injected store/provider plus the real store for one integrated round-trip.
- [x] Implement ReaderLibraryModel as a separate main-actor ObservableObject with injected ReaderLibraryStoring, published query/items/unreadableCount/isBusy/error/status. Snapshot captures/summary/language before Save; use generation tokens and owned tasks for search/read results. Search is cancellable/debounced or explicitly submitted; stale completions cannot replace current results. Preserve errors in the library rather than clearing a valid reader result. Await pending tasks in shutdown. UI cannot open an item while reader inference is busy.
- [x] Extend ReaderView with a Library action and Save on completed summaries, retaining current styling and controls. Keep the library as an alternate panel content view rather than a second dashboard. Library has a search field, newest-first list, empty/no-results/loading/error/corrupt-record notice, Reader back action and Close. Each row has a clear open action and a separately labelled Remove action. Removal uses a confirmation dialog with explicit destructive action. Save/repeated Save gives clear success feedback. Rows show title/date/kind and at most two preview lines; opened data remains complete. Fit the existing 470 × 650 window and keyboard navigation.
- [x] ReaderController creates the real library store at the default path only for normal integration, owns its model, passes it to views and awaits its shutdown. Test controllers with `integrationEnabled: false` must not touch the real library. Preserve browser inbox, capture focus, source controls and media cancellation. Reopening through the UI calls ReaderModel.restore directly and returns to reader content without inference.
- [x] Extend synthetic render support with library-empty, library-results, library-no-results, library-error and a saved-reader result using injected in-memory fixtures only. Never create/read the user's library from render modes. Existing reader renders remain compatible. Add explicit `--reader-library-preview` only if useful for a visible synthetic UI check; it must use a temporary root, fake provider and no OS capture/inbox/account access.
- [x] Run `./test-reader-library-model.sh`, `./test-reader-native.sh`, `./test-reader-media-native.sh` if present, and `./test-reader-shutdown.sh` with normal desktop access if needed. Use affected targeted checks once, then self-review/commit owned files. Report commands, RED/GREEN evidence and any runtime-only validation left to root in `.superpowers/sdd/library-task-2-report.md`.

### Task 3: Review, visual verification and delivery (root)

- [x] Review each task for spec compliance and quality using a unique diff package, and resolve material findings with focused checks before continuing dependent work.
- [x] Run the existing `./test.sh` once, build `./build.sh dist/library-preview`, verify strict/deep signature and relevant resource equality. Render new and existing synthetic reader states into ignored scratch; inspect the actual images and fix clipping/overflow/empty/error-state problems. Verify an explicit synthetic save/reopen path if available without persisting any real user capture.
- [x] Obtain a whole-stage review from base `af08d69`, including tests/lifecycle/storage and the recorded minor findings; resolve important issues and recheck changed paths.
- [x] Update `AGENTS.md` only for new durable storage/privacy rules, add library usage/status docs, update reader documentation from memory-only to explicit optional saving, and link STATUS.md to the new stage. Record original implementation versus external reuse honestly.
- [x] Package the verified preview to sibling `Catecho-Library-Reader.zip`, check ZIP integrity/hash, commit locally and leave a clean branch. Preserve the existing running media preview and its unsaved real result. Provide the new preview path and concise testing directions; switching normal apps can follow a user save/copy decision if it would discard their in-memory result.
