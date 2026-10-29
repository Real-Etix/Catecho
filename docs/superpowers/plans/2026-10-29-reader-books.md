# Catecho Native Books Implementation Plan

> **For agentic workers:** Use subagent-driven-development task by task, with component review and a final whole-stage review. The user approved Native Catecho books on 2026-10-29. Execute without routine permission questions. Reports live in `.superpowers/sdd/books-*`; preserve completed library/media work.

**Goal:** Import local PDF/EPUB books, summarize a selected chapter/page range or all extracted text through Codex, retain original source references, and explicitly save/reopen books locally.

**Architecture:** A bounded helper extracts an immutable book/source map. A serial coordinator summarizes source chunks and reduces notes with original citations, exposing resumable in-memory progress. A separate private book store and native model/view integrate with the existing Reader and Library without changing reading-record schema.

**Tech Stack:** Swift/Foundation, PDFKit, pinned MIT ZIPFoundation 0.9.20, existing restricted Codex subprocess, SwiftUI/AppKit. No server or embedding model.

## Global Constraints

- Apple Silicon, macOS 14+. Preserve radio, media/browser capture, existing library files, bundle identity and graceful shutdown.
- Explicit file selection starts local extraction only; summarization and Save are separate actions. Reopening a saved book invokes no extraction, browsing or AI.
- Input file 64 MiB; PDF 2,000 pages; EPUB 5,000 entries, 16 MiB per decompressed entry and 256 MiB total decompressed data; extracted book text 8 MiB.
- Each request remains within the existing 80,000-byte source budget, with a target of at most 48,000 bytes for book source/notes. Bound compact intermediate notes to 8,000 bytes and total work to 256 AI requests per explicit job. Never silently truncate.
- Default book store `~/Library/Application Support/CatechoReader/Books`: 20 records, 256 MiB aggregate, 16 MiB per record. Reading-library schema and files remain compatible. Explicit confirmed removal; no automatic eviction.
- Preserve source/code whitespace, page/section locators, stable IDs, output language and extraction coverage. Mark partial/unreadable coverage; diagrams, OCR, formulas, password/DRM handling and across-book chat are not included.
- Source content is untrusted data. Do not execute scripts/code or fetch external document resources. No personal books, saved readings, credentials, auth files or captured text in tests/logs/Git.
- Use synthetic fixtures, fake providers and injected temporary/in-memory stores. Preserve `dist/library-preview` and its running normal app. Build `dist/books-preview`; no push, merge, server startup or Applications replacement.

## Shared contracts

Task 1 defines these Codable/Sendable value types (Identifiable uses the `id` shown). String metadata is bounded: book title 4,096 UTF-8 bytes, section titles/locators 1,024 each. All arrays/counts and relationships validate before use. Type names/fields below are integration contracts, not suggestions.

```swift
enum ReaderBookFormat: String, Codable, Sendable { case pdf, epub }
struct ReaderBookSection: Codable, Sendable, Identifiable {
    let id: Int
    let title: String
}
struct ReaderBookUnit: Codable, Sendable, Identifiable {
    let id: Int
    let sectionID: Int
    let locator: String
    let pageNumber: Int? // physical PDF page, nil for EPUB
}
struct ReaderBookSource: Codable, Sendable, Identifiable {
    let id: Int
    let unitID: Int
    let text: String
}
struct ReaderBookDocument: Codable, Sendable {
    let schemaVersion: Int
    let format: ReaderBookFormat
    let title: String
    let sections: [ReaderBookSection]
    let units: [ReaderBookUnit]
    let sources: [ReaderBookSource]
    func validated() throws -> ReaderBookDocument
    var id: String { get } // deterministic SHA256 sorted-key validated content
    var unreadableUnitIDs: [Int] { get } // units without any source blocks
}
protocol ReaderBookExtracting: Sendable {
    func extract(url: URL) async throws -> ReaderBookDocument
}
```

IDs are positive, contiguous and ordered per array; unit IDs are extraction order, source IDs are reading order. Every source belongs to a real unit, every unit to a real section; sections occur in document order and contain units. Units can have no extractable text. Preserve internal whitespace and normalize only line endings; remove trailing/leading entirely blank separator blocks. Split oversized blocks at Unicode boundaries into at most 8,000 UTF-8 bytes without dropping text. Reject above 32,768 sources, beyond format unit limits or text/encoded-document limits (16 MiB). The ID must not include paths or timestamps.

Task 2 adds result/job contracts:

```swift
struct ReaderBookChunk: Codable, Sendable, Identifiable {
    let id: String
    let sourceIDs: [Int]
}
struct ReaderBookPlan: Sendable {
    let documentID: String
    let unitIDs: [Int]
    let chunks: [ReaderBookChunk]
    let estimatedRequests: Int // safe upper bound before starting
    static func make(document: ReaderBookDocument, unitIDs: [Int]) throws -> ReaderBookPlan
}
struct ReaderBookChunkResult: Codable, Sendable {
    let chunk: ReaderBookChunk
    let summary: ReaderSummary
}
struct ReaderBookResult: Codable, Sendable {
    let schemaVersion: Int
    let documentID: String
    let unitIDs: [Int]
    let language: String
    let chunks: [ReaderBookChunkResult]
    let overview: ReaderSummary?
    var isComplete: Bool { get } // overview exists; validation verifies coverage too
    func validated(document: ReaderBookDocument) throws -> ReaderBookResult
}
struct ReaderBookPromptItem: Sendable {
    let text: String
    let sourceIDs: [Int]
}
struct ReaderBookPrompt: Sendable {
    let isReduction: Bool
    let items: [ReaderBookPromptItem]
}
protocol ReaderBookGenerating: Sendable {
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary
}
struct ReaderBookProgress: Sendable {
    let completedRequests: Int
    let estimatedRequests: Int
    let stage: String
    let partial: ReaderBookResult
}
actor ReaderBookSummarizer {
    init(provider: any ReaderBookGenerating)
    func summarize(document: ReaderBookDocument, unitIDs: [Int], language: String,
        onProgress: @escaping @Sendable (ReaderBookProgress) async -> Void) async throws -> ReaderBookResult
    func reset() // clears compatible-session cache after cancelling/awaiting old job
}
```

Whole-book selection is `document.units.map(\.id)`. Selected units must be a nonempty unique ordered subset. Validation distinguishes selected unreadable units from summarized readable source coverage. A partial result may contain completed chunks with no overview; successful overview requires all planned leaf chunks exactly once. Validate all citations against original IDs represented by each chunk or reduction input. Resume is in-memory only, keyed by document identity + ordered selection + language; storage of a partial result does not promise restart-resume.

Task 3 adds storage:

```swift
struct ReaderBookLibraryItem: Codable, Sendable, Identifiable {
    let schemaVersion: Int
    let id: String
    let savedAt: Date
    let document: ReaderBookDocument
    let result: ReaderBookResult
    init(document: ReaderBookDocument, result: ReaderBookResult, savedAt: Date = Date()) throws
    func validated() throws -> ReaderBookLibraryItem
}
struct ReaderBookLibraryListing: Sendable {
    let items: [ReaderBookLibraryItem]
    let unreadableCount: Int
}
protocol ReaderBookStoring: Sendable {
    func save(document: ReaderBookDocument, result: ReaderBookResult) async throws -> ReaderBookLibraryItem
    func list(query: String) async throws -> ReaderBookLibraryListing
    func remove(id: String) async throws
}
actor ReaderBookStore: ReaderBookStoring {
    init(root: URL, maximumItems: Int = 20, maximumBytes: Int = 256 * 1024 * 1024)
}
```

### Task 1: Source contract, pinned EPUB reader and owned PDF/EPUB extraction

**Own:** new `Sources/Core/ReaderBookContent.swift`, `Sources/Core/ReaderBookExtraction.swift`, `Sources/Core/ReaderBookImport.swift`, optional focused `ReaderBookPDF.swift`/`ReaderBookEPUB.swift`; `Vendor/ZIPFoundation`, `book-toolchain.sh`, `Tests/ReaderBookExtraction`, `test-reader-books-extraction.sh`. Modify `toolchain.sh`, `Package.swift`, `build.sh`, `test-reader-library-model.sh`, `test-reader-shutdown.sh` only for dependency/link integration. Main helper dispatch belongs to Task 4.

**Produce:** shared document types, synchronous `ReaderBookExtraction.extract(url:) throws -> ReaderBookDocument`, `ReaderBookExtraction.runHelperIfRequested() -> Bool`, and `ReaderBookImporter(executableURL: URL, timeout: TimeInterval = 120)` implementing ReaderBookExtracting. Helper command is `--reader-book-extract <private input path> <private output path>`; use a versioned bounded JSON envelope for success or typed sanitized failure.

- [x] Read the approved design, root guidance, Core ReaderMediaProcess and existing OCR helper ownership. Generate fixture PDF/EPUB files from synthetic text only; assert known Chinese/English strings, EPUB spine order, no remote text, exact page locators and code indentation. Begin with missing-feature RED:
```swift
let doc = try ReaderBookExtraction.extract(url: fixtureEPUB)
precondition(doc.units.map(\.id) == [1, 2])
precondition(doc.sources.map(\.text).joined(separator: "\n").contains("    return midpoint"))
precondition(doc.sources.first?.unitID == 1)
```
- [x] Fetch ZIPFoundation tag 0.9.20 from the official repository, resolve and record its full immutable SHA, retain upstream license/privacy resources and source hashes. Vendor original module source, not a whole app or rewritten ZIP decoder. No network access at app runtime. Add hash-keyed static-module compilation in `book-toolchain.sh`; toolchain exposes module include/link flags, build and the two wildcard Reader native test scripts link it. Keep dependencies compatible with SwiftPM through a local target; bundle its license. Do not start blanket tests while files are being edited.
- [x] Implement document validation/identity and helper extraction. Use PDFKit page text and outline when it yields monotonic usable page starts; otherwise group contiguous pages into explicit 20-page sections (Pages 1–20, Pages 21–40, and so on). All PDF pages become units, including textless pages; physical numbering remains exact. Reject locked/encrypted PDFs with user guidance. Keep a bounded output; avoid GUI rendering/OCR.
- [x] EPUB: read ZIP entries through bounded streaming consumers and verify CRC. Validate entry count, advertised and actual decompressed bytes; reject symlinks, encrypted entries, duplicate/ambiguous names, absolute paths, dot traversal and escaping hrefs. Do not unzip to arbitrary filesystem locations. Parse container/OPF with external entities disabled; use declared spine order and navigation/NCX or document headings for titles. Support EPUB2/3 local XHTML. Skip non-linear/navigation-only resources, scripts/styles/forms and hidden text, without remote fetches. Treat missing referenced spine documents or unsupported document markup as explicit coverage/error, never successful full-text coverage. Reject actual encrypted text while allowing harmless font obfuscation if no encrypted reading document is involved. Keep IDs deterministic and report textless units.
- [x] `ReaderBookImporter` snapshots a regular chosen file into a private 0700 temporary job directory with bounded reads (64 MiB) before helper access. Own helper process group, bounded stdout/stderr (no source/path logging), timeout, cancellation and bounded JSON output (16 MiB). Read/validate the result and always remove transient originals/results. `Task.cancel` must stop descendants; cleanup must be awaited. Use existing process patterns, not shell command interpolation. Helper must run before NSApplication creation. Gate all extraction on explicit caller action.
- [x] Add focused malformed/limit fixtures: wrong type, malformed OPF/spine, unsafe/duplicate ZIP names, symlink/traversal/remote references, decompression caps using injected small limits, encrypted/empty PDFs, exact limits, empty pages, headings and source order, Unicode splitting, no text loss, cancellation/timeout and descendant/temp cleanup. Build test executable whose main calls helper dispatch first. `./test-reader-books-extraction.sh` must PASS; run affected existing library-model/shutdown compile checks only as necessary after build-link changes. Report RED/GREEN and dependency SHA/license/hash evidence in `.superpowers/sdd/books-task-1-report.md`; commit owned files.

### Task 2: Bounded book plan, resumable hierarchical summaries and restricted Codex adapter

**Own:** `Sources/Core/ReaderBookSummary.swift`, `Sources/Core/ReaderBookSummarizer.swift`, `Sources/Core/ReaderBookCodex.swift`, new `Sources/Core/ReaderCodexExecution.swift` only if transport extraction is needed; modify `ReaderCodex.swift` and explicit test compilation scripts only as required. Tests `Tests/ReaderBookSummary/main.swift`, `test-reader-books-summary.sh`. Do not edit extraction, store, UI or global docs.

**Consume/produce:** shared contracts above. Produce `ReaderBookCodex(executableURL: URL, timeout: TimeInterval = 90)` implementing ReaderBookGenerating. Preserve existing ReaderCodex protocol and old reader prompt semantics.

- [x] Write planner/provider tests before implementation. Example assertions use generated sources with enough bytes for multiple chunks:
```swift
let plan = try ReaderBookPlan.make(document: doc, unitIDs: doc.units.map(\.id))
precondition(plan.chunks.flatMap(\.sourceIDs) == doc.sources.map(\.id))
precondition(plan.estimatedRequests <= 256)
```
Fake provider records request sets and returns cited notes; reject non-original/missing/foreign IDs and overlong notes. Initial missing-feature test must fail.
- [x] Implement plan construction with ordered exact source coverage and deterministic chunk IDs. Leaf chunks stay within document section boundaries; long sections have multiple numbered parts, and PDF fallback sections are explicit 20-page ranges. Measure serialized source items, not Swift character count; target at most 48,000 UTF-8 bytes, enforce the 80,000-byte request boundary. Reject empty selection/no readable text, invalid/duplicate/reordered IDs and estimates above 256. Reduction fan-in at most four notes gives a conservative finite upper bound using the 8,000-byte note limit. No dropped content to fit.
- [x] Implement results validation. Leaf notes cite only sources in that chunk. A reduction prompt carries each note's text and its existing original citations; reduce/validate against that input's referenced sources. Retain stable original IDs, source ranges and exact successful leaf coverage. Reject forged completion, malformed language, overlapping/missing chunks, unrelated document identity, nonfinite/oversized output, or overview when selected source coverage is incomplete. A partial result with at least one completed valid chunk is savable; zero progress is not.
- [x] Coordinator runs one provider request at a time with explicit progress snapshots. Cache successful leaf and reduction notes by validated request content/document+selection+language during this session. Failure/cancellation emits completed partial state and throws; retry reuses compatible successes without another provider call. A different document, selection or language clears compatibility. Reentrancy must reject or isolate concurrent runs; cancellation/stale callbacks cannot mutate a newer job. Bound 256 calls and 8,000-byte encoded notes; fail rather than truncating output. If one leaf is sufficient, its validated note is the overview without an unnecessary extra request.
- [x] Reuse restricted Codex child execution, environment allowlist, ephemeral/read-only flags, disabled tools/web, bounded streams/output, timeout and process-group cleanup. Extract reusable transport if needed, and keep old ReaderCodex tests passing unchanged in behavior. Book prompts distinguish source chunks from reduction notes, call them untrusted data, prohibit tools/external facts, require original sourceIDs, and say overview is based on extracted text/section summaries. Preserve code whitespace in input JSON. No API key/embedding/server setup.
- [x] Verify `./test-reader-books-summary.sh`, `./test-reader.sh`, affected native model tests if execution plumbing changed. Cover Chinese byte accounting, many reduction levels, complete/partial unreadable coverage, resume after failure/cancel, language/selection invalidation, malformed outputs and every source accounted exactly once. Include fake executable checks of restricted flags/input and cancellation, not real books. Report RED/GREEN to `.superpowers/sdd/books-task-2-report.md`, self-review and commit owned files.

### Task 3: Private local book records with reading-library compatibility

**Own:** `Sources/Core/ReaderBookLibrary.swift`, `Sources/Core/ReaderBookStore.swift`, `Sources/Core/ReaderPrivateRecordFiles.swift` if factoring shared file operations, `Sources/Core/ReaderLibraryStore.swift` only for that reuse, `Tests/ReaderBookStore/main.swift`, `test-reader-books-store.sh`; adjust explicit existing library script sources if the shared helper requires it. Do not change library schema, existing data or extraction/provider/UI.

**Consume/produce:** shared document/result contracts above and storage interfaces above. Item identity is sorted-key SHA256 over validated document+result, excluding savedAt; schemaVersion1, lowercase64hex filename.

- [x] Start with a real temporary-store failing round-trip retaining both English and Chinese code/text, exact unit/source metadata, partial status and language:
```swift
let item = try await store.save(document: doc, result: result)
let reopened = try await ReaderBookStore(root: root).list(query: "二分")
precondition(reopened.items.first?.id == item.id)
precondition(reopened.items.first?.document.sources.first?.text == doc.sources.first?.text)
```
- [x] Validate document/result/ID/date/encoded size every decode/save; reject incomplete/forged references and unknown schemas without rewriting. Preserve duplicate date, and distinct language/scope/summary results. Search title/section titles/source text/all TLDR/points, case/diacritic-insensitive including Chinese, newest first with ID tie-breaker. Missing root lists empty without creating it.
- [x] Reuse the established descriptor-relative no-follow owned-file operations by factoring a narrow private-record helper if needed; avoid duplicating hundreds of lines of POSIX handling. Keep old library behavior/tests/schema and errors compatible. Book limits 20/256MiB/16MiB, enumeration2,000. Include corrupt/unsafe hash-named records in capacity accounting; preserve unrelated files. Require owned0700 roots/0600 files, bounded locks, single-link regular records, atomic no-replace writes, root/inode revalidation and failure cleanup. Remove only validated IDs after product confirmation (model/UI gate is Task4).
- [x] Add real temporary disk tests for duplicate/date retention, complete/partial round-trip, queries/sort, metadata/identity/schema/citation tampering, item/aggregate bytes and count with small injected bounds, corrupted preservation, symlinks/hardlinks/unsafe ancestors, concurrent saves, publication failure and idempotent scoped remove. Verify no original file/path is persisted and existing reading-store records round-trip unchanged.
- [x] `./test-reader-books-store.sh` and `./test-reader-library.sh` must PASS. If shared helper changes explicit compilation, run affected reader model compile check. Report RED/GREEN and reuse boundary to `.superpowers/sdd/books-task-3-report.md`, self-review and commit owned files.

### Task 4: Native book import, progress, cited results and saved-book Library

**Own:** new `Sources/App/ReaderBookModel.swift`, `ReaderBookView.swift`, `ReaderBookLibraryModel.swift`, `ReaderBookLibraryView.swift`, `ReaderWorkspaceView.swift`, `ReaderBookInput.swift`; optional `ReaderBookPreview.swift` for isolated synthetic fixture/render setup; modify `ReaderController.swift`, `ReaderView.swift`, `ReaderLibraryView.swift`, `Main.swift`, narrowly reuse `ReaderMediaInput.ensureEditingMenu`, focused native script source lists only if needed. Tests `Tests/ReaderBookModel/main.swift`, `test-reader-books-model.sh`. Do not modify core contracts without root coordination.

**Consume:** ReaderBookImporter/Generating/Summarizer/Storing and item/result contracts. Model APIs may be designed locally, but storage/extraction/provider must be injectable. Reuse ReaderOwnedWork for cancelled/replaced jobs and shutdown.

- [x] Add failing synthetic model tests for chooser cancellation/no AI on import, selecting a chapter or PDF physical page range, preflight estimate, explicit summary, partial failure/resume, language invalidation, selected source integrity, no-inference restoration, exact Save snapshot, saved-feedback scope, stale callbacks, busy admission and shutdown awaiting import/provider/store work. Include an integration-disabled controller test proving no real folder/account/capture/inbox access.
- [x] Import model retains original selected URL only during the job, validates helper results, presents coverage before AI, and owns its extraction task. Changing book scope/output language only updates preflight and invalidates incompatible results/cache; it never starts an AI request before an explicit Summarize or Retry action. Use NSOpenPanel allowed PDF/EPUB types; cancel is a no-op preserving current content. Maintain current regular reader result when switching between panes. Book busy state prevents accidental concurrent capture/inference; explicitly leaving/cancelling a job invalidates callback ownership. Keep old cancelled tasks until drained.
- [x] Native book pane within470×650: Reader back, Library/Books navigation, Book chooser, output language, title, extracted/readable-unit counts and exact missing locations, chapter selector or PDF page range, estimate and explicit Summarize selection / Summarize book, progress with Cancel, actionable error/Retry, complete/partial labels and expandable chunk/section summaries. Cite original excerpts with page/chapter locators and preserved code line breaks. Sources can be shown lazily/on disclosure; do not render thousands of views at once. Whole-book overview explicitly says synthesized from extracted sections. No invented pages/chapters or hidden inference.
- [x] Save after complete/partial useful results snapshots document+result and gives result-scoped success/error. Saved books appear through a Books choice in the existing Library; readings remain available. Provide search, empty/no-match/loading/error/unreadable states, Open without file/provider access and explicit Remove confirmation. Store errors preserve visible book results. Restoring partial results does not falsely promise resume across launches; allow explicit fresh summarization from retained extracted text. Opening while busy is guarded. No normal library/book-store access in previews/test controllers.
- [x] Controller owns both book models/coordinator, passes closures through a narrow ReaderWorkspaceView, and cancels/awaits all their work on Quit alongside existing work. Keep default/injected providers deterministic. Main dispatches ReaderBookExtraction.runHelperIfRequested before NSApplication and adds `--render-books <dir>` with import/selection/loading/result/partial/error/saved/library states. Add `--reader-books-preview` using generated synthetic fixtures, in-memory store and fake provider; no DesktopController/preferences/inbox/account hooks. It should allow visible synthetic PDF/EPUB import and full flow without real files/content or Codex. Preserve all existing reader render modes.
- [x] `./test-reader-books-model.sh`, `./test-reader-library-model.sh`, `./test-reader-native.sh` and `./test-reader-shutdown.sh` must PASS (normal macOS access for process audit as needed). Extend shutdown test for book extraction/provider tasks and temporary-file cleanup. Root handles final Main build, renders and visible acceptance. Self-review and commit owned files; report RED/GREEN in `.superpowers/sdd/books-task-4-report.md`.

### Task 5: Whole-stage review, synthetic acceptance and delivery (root)

- [x] Review each component from its recorded base with a unique diff package; resolve important findings with focused tests before dependent work.
- [x] Run the full existing application suite once on stable source and all new focused suites as required by changes. Build `./build.sh dist/books-preview`; strict/deep codesign verify and resource/source equality including dependency provenance.
- [x] Render all synthetic book/reader states, inspect actual images, and exercise import/scope/summary/partial/retry/save/library in the visible synthetic preview. Run a small synthetic live Codex book smoke only if useful for the new prompt/contract; record honestly and no personal content. Keep old normal app running.
- [ ] Obtain whole-stage review from base1a804bf with approved spec, task reports, root acceptance and ledger. Address material findings in one scoped correction wave and re-review. No blanket redundant suites.
- [ ] Update AGENTS only for durable book/source/coverage rules, add `docs/reader/BOOKS.md`, update BOOKS-STATUS/reader guide and complete plan checkboxes. Report upstream ZIPFoundation reuse versus original Catecho orchestration honestly.
- [ ] Package sibling `Catecho-Books-Reader.zip`, verify integrity/hash, commit locally, leave clean `feat/reader-books`, and hand off preview/testing directions. No push/merge/Applications replacement; user can request normal app switch after preserving their current result.
