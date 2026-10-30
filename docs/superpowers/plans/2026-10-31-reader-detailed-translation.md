# Detailed translation implementation plan

> **For agentic workers:** Use subagent-driven-development task by task, with component review and final whole-stage review. The user approved the design and implementation on 2026-10-31. Continue without routine permission questions. Reports and recovery notes live in `.superpowers/sdd/translation-*` and `progress.md`.

**Goal:** Right-click selected text in Chrome articles or Preview PDFs to receive a faithful translation and useful language explanations in Catecho through the existing Codex backend.

**Architecture:** A bounded translation contract/provider uses existing restricted JSON transport. Typed browser requests share private inbox infrastructure while a native Service supplies its selected-text pasteboard directly. One owned native translation session and panel share admission with the existing Reader controller and preserve the Reader/Books state.

**Tech Stack:** Swift/Foundation, AppKit/SwiftUI, existing Codex CLI, Manifest V3 JavaScript, Python standard-library native messaging. No new packages or services.

**Base:** `73750ad`; design proposed at `f59f790`. Existing isolated worktree, branch `feat/reader-detailed-translation`. Approved spec: `docs/superpowers/specs/2026-10-31-reader-detailed-translation-design.md`.

## Global Constraints

- Supported baseline: Apple Silicon, macOS 14+. Keep newer APIs availability-guarded.
- Reading starts only through an explicit action. No background selection monitoring or hover inference.
- First supported apps: Chrome articles + Preview PDFs. Services is a text handoff, not Apple's translation engine. Do not promise a global top-level context-menu insertion or Chrome PDF-viewer support.
- Accept nonempty selections up to **12,000 UTF-8 bytes**, rejecting larger selections with a smaller-passage suggestion. One explicit translation uses one request; no hidden chunking, automatic retries or silent truncation. Preserve source whitespace and line breaks apart from normalizing CRLF/CR line endings.
- Validate structured output with original block IDs: every selected block has one nonblank translation in original order, with no missing, repeated or fabricated IDs. Explanatory entries can refer only to those original blocks. Bound the encoded result at **128 KiB** and explanatory lists at ten entries each. Structural validation does not prove semantic translation accuracy.
- Only the selected text is context. No silent surrounding text, hidden PDF pages, history, full book, whole-page capture or OCR. Metadata must be supplied, not invented.
- Default target is **简体中文**, with **English** and **繁體中文** choices. Remember only the preferred target language. Changing target stages a new request; **Translate** starts it.
- Keep translated text and explanations in memory only. Clipboard writes occur only on Copy. Existing Save and library schemas remain unchanged.
- Keep the existing restricted Codex JSON transport, disabled tools/web, isolated temporary files, timeout and process-group cleanup.
- Both entry points share controller-level admission with capture, media, summary and book/question jobs. No translation overlap while owned work or cancelled cleanup is pending. Busy incoming requests are visibly waiting, not silently discarded or substituted into summaries.
- Cancel and Quit include translation work and cleanup. Stale completions cannot replace a newer selection. Pending-state changes notify controls, including final cleanup drainage.
- Preserve existing summary-request queue behavior and standalone suites. Do not change stored ReaderCapture schema. An unsupported translation envelope must be rejected by an old component, not silently summarized.
- Preserve the incumbent cream/ink/sage style and 470 × 650 native panel. The translation has a separate panel and does not replace Reader/Book/Q&A/Library state.
- Tests/previews use generated text and injected private stores/providers. No personal capture, live account or normal library in preview. No app/profile registration, Applications replacement, push or merge merely for tests; prepare concrete artifacts before any necessary registration step.

## Task 1: Bounded translation data and restricted provider

**Owned files:** create `Sources/Core/ReaderTranslation.swift`, `ReaderTranslationCodex.swift`, `Tests/ReaderTranslation/main.swift`, `test-reader-translation.sh`. Existing `ReaderCodex.executeJSON` is consumed unchanged; report any unavoidable transport change before making it.

**Interfaces produced:**

```swift
struct ReaderTranslationSelection: Codable, Sendable {
    enum Kind: String, Codable, Sendable { case selection, clipboard }
    let kind: Kind
    let title: String
    let text: String
    let sourceURL: String?
    func validated() throws -> Self
}
struct ReaderTranslationBlock: Codable, Sendable { let id: Int; let text: String }
struct ReaderTranslationDocument: Sendable {
    let selection: ReaderTranslationSelection
    let blocks: [ReaderTranslationBlock]
    init(selection: ReaderTranslationSelection) throws
}
struct ReaderTranslationPassage: Codable, Sendable { let sourceID: Int; let text: String }
struct ReaderTranslationExplanation: Codable, Sendable {
    let quote: String
    let explanation: String
    let sourceIDs: [Int]
}
struct ReaderTranslationResult: Codable, Sendable {
    let translations: [ReaderTranslationPassage]
    let meaning: String
    let terms: [ReaderTranslationExplanation]
    let structures: [ReaderTranslationExplanation]
    let ambiguity: String
    let examples: [String]
    func validated(document: ReaderTranslationDocument) throws -> Self
}
protocol ReaderTranslating: Sendable {
    func translate(document: ReaderTranslationDocument, language: String) async throws -> ReaderTranslationResult
}
struct ReaderTranslationCodex: ReaderTranslating {
    init(executableURL: URL, timeout: TimeInterval = 90)
}
struct ReaderTranslationRequest: Codable, Sendable {
    let type: String // exactly "translation-request"
    let schemaVersion: Int // exactly 1
    let selection: ReaderTranslationSelection
    static func decode(data: Data) throws -> Self
    func validated() throws -> Self
}
```

Language strings are exactly `en`, `zh-Hans`, `zh-Hant`. Source titles are at most 512 UTF-8 bytes and URLs at most 4,096; sourceURL, if present, must be credential-free HTTP(S), otherwise reject. Reject NUL. Validate raw selection byte size before newline normalization; whitespace-only input is empty. Do not use ReaderCapture's whitespace-collapsing normalization.

- [x] Write failing Core fixtures before implementation. Include Unicode byte boundaries, CRLF normalization, exact indented code preservation, invalid URL/type/version/NUL, missing/duplicate/reordered result IDs, fabricated explanatory references, oversized JSON and count limits. Example assertions:

```swift
let input = ReaderTranslationSelection(kind: .selection, title: "Fixture", text: "A sorted range.\n\n    mid = (lo + hi) / 2", sourceURL: nil)
let document = try ReaderTranslationDocument(selection: input)
precondition(document.blocks.map(\.text).joined() == document.selection.text)
let invalid = ReaderTranslationResult(translations: [], meaning: "Meaning", terms: [], structures: [], ambiguity: "", examples: [])
precondition((try? invalid.validated(document: document)) == nil)
```

Run `./test-reader-translation.sh`, record expected missing-contract RED.

- [x] Implement the contracts. Split nonempty paragraphs into sequential blocks without losing any original bytes after newline normalization (including separators/indentation); IDs are 1-based. A long single paragraph is one block. Blank-only separators belong to a neighbouring block, never form an empty translatable block. Original block texts joined must equal validated selection text. Reject unsupported targets before provider launch. Result `translations.map(\.sourceID)` must exactly match document IDs; all translations and meaning are nonblank. `terms` and `structures` each contain at most ten nonblank entries with nonempty unique known IDs and quoted wording actually contained in the cited original text. `examples` has at most ten nonblank entries. Ambiguity may be empty. The total JSON-encoded result is at most 128 KiB; lists must not be silently trimmed.
- [x] Implement `ReaderTranslationCodex` through existing `ReaderCodex.executeJSON(prompt:schema:)`, one call only. Use a fixed strict JSON schema, selected blocks and target language encoded as data, source-instruction resistance, full-translation requirement, context-only explanations, labelled generated examples and honest ambiguity. Retain code/formulas/names/numbers appropriately. Validate the decoded result again. No external tools/web/facts or second pass.
- [x] Fake CLI tests verify actual schema, restricted flags, bounded request/output, valid result, malformed/unknown IDs, failure, timeout/cancel and owned temporary cleanup. Use existing fixture patterns, bounded waits with descriptive assertions and no real account. Run focused Core translation tests and isolated existing `./test-reader.sh` regression, not concurrently with heavy compiler work because its known one-second startup fixture is timing-sensitive. Self-review, commit only scoped files, write `translation-task-1-report.md` with RED/GREEN commands, exits, exact APIs and concerns. Obtain task review.

## Task 2: Chrome selection command and compatible private inbox transport

**Owned files:** `BrowserExtension/worker.mjs`, `capture.mjs` only if needed for shared validation, `manifest.json` version/description only, `native_host.py`, scoped tests in `BrowserExtension/tests`; `Sources/Core/ReaderInbox.swift`, `Tests/ReaderInbox/main.swift`, `test-reader-inbox.sh`. Update `Tests/BrowserPackage`/packaging allowlist only if an actual new browser runtime file is required. Do not edit native app or root version.

**Consumes:** Task1 `ReaderTranslationRequest` JSON shape and validation bounds. Exact browser payload:

```json
{"type":"translation-request","schemaVersion":1,"selection":{"kind":"selection","title":"Fixture article","text":"Selected words","sourceURL":"https://example.test/article"}}
```

**Produces:** existing `ReaderInbox.pendingCount()`/`dequeue()` remain summary-only and source-compatible. Add `pendingTranslationCount() throws -> Int` and `dequeueTranslation() throws -> ReaderTranslationSelection?`. Reuse existing candidate ordering and secure read/consume helpers. The native host routes validated translation files into the same private inbox with filename `translation-<uuid>.json`; summaries keep existing UUID filenames. Prefix selects a lane only; Swift still validates the actual strict envelope before dispatch. All files share existing 20-entry enqueue bound and 24-hour consume expiry. Reject wrong envelope/prefix combinations; never reinterpret a translation envelope as a summary. Existing summary dequeue ignores translation-prefixed entries and vice versa.

- [x] Add failing JS worker tests for a selection-only `catecho-translate-selection` menu, direct event selection transfer, no executeScript/whole-page fallback, absent/oversized selection, and visible native-host failure. Verify ordinary reading commands unchanged. Add Python host tests covering new envelope cleaning/validation, prefix, atomic private publication, bounds and legacy captures. Add Swift typed-lane fixtures proving interleaved summary/translation messages each consume exactly once, expiry, symlink refusal, malformed removal and no accidental legacy decoding. Record behavioral REDs.
- [x] Add the menu title **Translate & Explain with Catecho**, contexts `selection`, HTTP(S) document patterns, using `info.selectionText`. Reuse the fixed native host and error badge handling. No new permissions or injection. Use a valid event frame HTTP(S) URL, or current tab HTTP(S) URL when the frame URL is not usable; never send an internal browser-extension URL or local file path. Keep metadata limits consistent with Task1. Selection click never falls back to page capture.
- [x] Add explicit native-host translation routing with a cleaned exact request envelope. Bound framing before allocation; preserve stdout protocol, atomic mode0600 files/private directory, shared queue lock and cap. `handle_message` response text distinguishes translation. Legacy messages retain their prior behavior. Unknown types/versions reject. Forward text as JSON only, never shell arguments.
- [x] Implement shared secure inbox reading with lane wrappers. Keep the existing summary method signatures and arrival semantics. Update only the standalone inbox runner's explicit source list for its new contract dependency. No stored-library schema change. Example fixture expectation:

```swift
let counts = try (inbox.pendingCount(), inbox.pendingTranslationCount())
precondition(counts == (1, 1))
let translated = try inbox.dequeueTranslation()
let captured = try inbox.dequeue()
precondition(translated?.text == "Selected words" && captured?.text == "Legacy summary")
```

- [x] Run `./test-reader-inbox.sh`, `node --test BrowserExtension/tests/*.test.mjs`, `PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s BrowserExtension/tests -p 'test_*.py'`, `python3 -B Tests/BrowserPackage/main.py`. Use temporary fixtures only; no user's browser registration. Commit scoped changes and report `translation-task-2-report.md` with RED/GREEN, wire shape and source-list compatibility. Obtain task review.

## Task 3: Native Service, translation panel, admission and shutdown

**Owned files:** create `Sources/App/ReaderTranslationModel.swift`, `ReaderTranslationView.swift`, `ReaderTranslationService.swift`, `ReaderTranslationPreview.swift`; modify `ReaderController.swift`, `ReaderWorkspaceView.swift`, `DesktopController.swift`, `Main.swift`, and `build.sh` **only for NSServices metadata**. Create `Tests/ReaderTranslationModel/main.swift`, `test-reader-translation-model.sh`; extend existing `Tests/ReaderShutdown/main.swift`/runner for owned translation. Existing focused test initializer/source-list compatibility edits only if necessary. Do not change Core/provider/store schemas or root version.

**Consumes:** Task1 types/provider and Task2 inbox wrappers. **Produces:** `ReaderController.translation`, optional injected `translationProvider` and target-language preferences (no real provider/default preferences in synthetic tests), and main-actor `submitTranslation(_ selection: ReaderTranslationSelection) throws`, `translateClipboard()`, `showTranslation()`, `hideTranslation()`. Existing reader/book callers remain source-compatible. An internal test-visible `pollTranslationRequests()` can deterministically drain injected queues without production timers.

Translation session model exposes validated selection/document, staged target, last result and its actual target, progress/error/busy/pending state, a bounded FIFO of accepted requests and Copy text. Additional private helpers are allowed; report the exact interfaces. Service entry: `ReaderTranslationService(receive: @escaping @MainActor (ReaderTranslationSelection) throws -> Void)` with Objective-C selector `translateSelection:userData:error:` and a handler receiving its provided NSPasteboard, not `.general`.

- [x] Add failing synthetic model/controller/service tests. Cover one explicit request; queued busy admission and automatic start after capture/reader/summary/question/translation cleanup; exact summary/book/Q&A/Save state preservation; target change makes no call and cannot mislabel an old result; invalid input; provider failure/retry; stale callbacks; cancel-before-start and repeated Cancel; maximum20 pending in-memory requests with visible rejection on overflow; no shutdown admission; actual Service pasteboard valid/invalid/empty; no replacement pasteboard writes and prompt synchronous return. Use bounded waits and suspended provider/capture fixtures. Verify queue start after cleanup with no unrelated edit.
- [x] Implement the model with `ReaderOwnedWork`, revision invalidation and injectable preferences. Remember only target language, default `zh-Hans`. Each incoming request records the current target when accepted. New selection is queued while other owned work is pending; show waiting count/status and the pending selection when no active result exists. Completion may start the next explicitly submitted request; do not auto-retry failures. Invalid and overflow inputs surface actionable errors. Cancel stops the active request; queued accepted requests remain individually distinguishable and offer **Clear waiting** to stop future queued work. If no active request but waiting exists, Cancel clears the waiting requests. Do not mistake closing the panel for cancellation.
- [x] Integrate admission centrally in ReaderController. Resolve production translator from the existing Codex candidate paths, use an unavailable provider otherwise, and never choose a real provider in fake previews. Existing Reader/Book UI actions and controller starts reject while translation work/cleanup is pending; queued translations wait for all other owned jobs, including retired work. Preserve existing Reader replacement behavior outside translation. Observe completion/pending transitions to pump waiting work without requiring user edits; retain production inbox polling as inbound delivery. Browser translations can enter their own lane even if a legacy summary waits for Next; do not auto-consume that summary. Update key/hide handling so Escape hides only the active translation panel. Shutdown closes admission, cancels translation and clears pending requests before awaiting every owner.
- [x] Implement the native Service and advertisement. Register `NSApp.servicesProvider` only after the production ReaderController is ready; never register during preview/render tests. `NSServices` uses menu **Translate & Explain with Catecho**, `NSMessage` **translateSelection**, `NSPortName` **Catecho**, `NSSendTypes` **public.utf8-plain-text**, an empty `NSRequiredContext` dictionary for menu discovery, and no return types. Handler copies `.string` text immediately from the supplied pasteboard, validates before scheduling, supplies a generic accurate title **Selected text**, and returns promptly. No document replacement or global clipboard fallback. Add menu commands **Translate Clipboard…** and **Detailed Translation…** to reveal/recover the panel. Native service registration/availability errors must not break normal app launch.
- [x] Implement the native panel in the incumbent style. Translation first; show original blocks, meaning, terms, structure, ambiguity and labelled generated examples when nonempty. Use original block references and selectable/copyable text, code whitespace, scrolling and correct Chinese wrapping. Target editing is staged; **Translate** reruns only on explicit click and displayed results retain their actual target. Provide Cancel/Retry, Copy translation/Copy all, waiting status/Clear waiting, errors and a truthful selected/copied scope label. Never call Apple Translation or store text with existing Save.
- [x] Add isolated `--reader-translation-preview` and `--render-translations <directory>` entrypoints. Fake English/Chinese excerpts/provider and in-memory stores only; synthetic text input can test paste, Cancel/Retry, queue and Copy. Add deterministic fake markers for slow/error cases; they have no production effect. No normal inbox/account/preferences, Service registration or real browser capture in preview.
- [x] Extend actual owned-shutdown CLI fixture to cover translation provider process groups and temporary files after parent exit. Run `./test-reader-translation-model.sh`, existing `./test-reader-book-question-model.sh`, `./test-reader-books-model.sh`, `./test-reader-library-model.sh`, `./test-reader-native.sh`, and shutdown with normal process inspection when sandbox blocks it. Do not rerun Core/aggregate without a source change. Self-review and commit scoped files; full report `translation-task-3-report.md` with test outputs and integration interfaces. Obtain component review.

## Task 4: Final acceptance, review, documentation and delivery (root)

**Owned files:** root `build.sh` version only (0.13.0/build30), Chrome `manifest.json` delivery version (0.3.0) and its existing package version assertion, root/browser/native guidance only for durable rules, README/reader setup/stage status and plan, optional generated screenshot. Browser setup instructions and package output may be updated after Task2 completes.

- [x] Record approved design, plan and clean baseline; maintain task review/commit evidence in the stage status and recovery ledger. No repeated design approvals.
- [x] After Core/transport inputs are stable, run existing aggregate `./test.sh` once and record source fingerprints. Repeat only if relevant inputs change or a concrete concern remains. Preserve recorded timing/sandbox limitations of existing fixtures.
- [x] Run a tiny actual translation-provider smoke with generated English technical text to Chinese and generated Chinese text to English, checking block coverage, output structure and original wording. Two planned calls, no personal data; keep this evidence separate from deterministic/native checks.
- [x] Build separate `dist/translation-preview/Catecho.app`, version0.13.0/build30. Verify source fingerprints, deep/strict signature, resource bytes, existing upstream provenance and NSServices metadata. Package clean Chrome assets into a separate translation companion folder; preserve prior Questions artifacts.
- [x] Render and inspect translation states and affected Reader/Books states. Exercise visible synthetic translation, Copy/paste, target staging, errors/retry, Cancel, queue/wait/drainage, Escape and Quit. Test Service callback with private pasteboard. Build a generated article/PDF for Chrome/Preview right-click acceptance; if installed registration is not yet authorized/available, prepare exact setup/app artifacts and report the remaining gate accurately instead of claiming the real menu flow passed.
- [x] Obtain final whole-stage review from base73750ad with full generated diff, approved spec/plan, all reports and screenshots. Resolve findings in one scoped wave, affected tests and re-review; refresh changed artifacts.
- [x] Produce sibling `Catecho-Detailed-Translation.zip` and an extension package, verify archive integrity, app byte equality/executable mode and SHA-256. Update `AGENTS.md` only with durable rules; finalize status/plan and setup guide. Commit documentation and verify clean Git. Retain branch/worktree without push/merge. Give the user concrete app/extension/guide links and any necessary final registration action with its reason.
