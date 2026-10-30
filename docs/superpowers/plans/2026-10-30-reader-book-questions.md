# Cited book questions implementation plan

> **For agentic workers:** Use subagent-driven-development task by task with scoped review and a final whole-stage review. The user approved cited native book Q&A on 2026-10-30. Continue through implementation and verification without routine permission questions. Reports live in `.superpowers/sdd/questions-*`.

**Goal:** Ask one question about the open PDF/EPUB's selected extracted text and receive a bounded, cited answer inside Catecho.

**Architecture:** Reuse validated book sources/chunks and the restricted Codex process boundary. A separate question coordinator reads every selected chunk, reduces question-specific notes and retains compatible partial work only in memory. A native Ask pane shares the book's scope but keeps summaries and saved records independent.

**Tech stack:** Swift concurrency, Foundation, SwiftUI/AppKit; existing Codex CLI adapter and book extraction. No new packages or services.

**Base:** `1aa9634`; branch `feat/reader-book-questions`, existing isolated checkout. Design: `docs/superpowers/specs/2026-10-30-reader-book-questions-design.md`.

## Global constraints

- Supported baseline: Apple Silicon, macOS 14+. Keep newer APIs availability-guarded.
- Keep the existing bundle identifier and executable name for compatibility; use isolated preview preferences and caches for visual tests.
- Reading starts only through an explicit action. Hover may reveal controls or cached content; it must not start capture or inference.
- Keep the native cream/ink/sage styling and existing 470 × 650 Book Reader panel.
- Question: nonblank, no NUL, at most 2,000 UTF-8 bytes. Reject oversize input visibly; do not silently shorten it.
- Each request's encoded data payload, including question and source/notes, remains at most 80,000 UTF-8 bytes. Source chunks target at most 48,000 bytes; compact evidence notes and final answer each remain at most 8,000 encoded bytes. Measure actual serialized payloads, including metadata and JSON escaping.
- Keep at most 256 requests per explicit question job. Preflight the conservative leaf/reduction bound before starting; for `n` leaves, allow at most `2n − 1` calls and at most 128 leaves.
- Include every extracted source block in the chosen ordered scope exactly once in leaf work. Preserve original IDs, page/section locators and source/code whitespace; report unreadable and unprocessed coverage.
- Both summaries and questions use the same controller-level job admission policy: no overlap with capture, import, reading, media or another book job. Disabled UI is not the only guard. Retain cancelled tasks until cleanup finishes; Quit awaits question work just as it awaits other reader jobs.
- Question cache compatibility includes document identity, ordered scope, exact question, language and prompt version. Never reuse generic summary caches as question evidence. Import/reopen clears Q&A.
- Q&A is session-only. Copy answer is explicit; existing Save/library schema and files remain unchanged. Prior questions are not implicit conversation context.
- Source text and model notes are untrusted. Preserve existing restricted execution flags, no tools/web/external facts and owned-process cleanup. Do not execute book code.
- Tests/previews use synthetic content and isolated stores. Preserve the running Books app and all delivered previews. No installation, Applications replacement, push or merge.

## Task 1: Question contracts, bounded coordinator and restricted provider

**Files owned:**
- Create `Sources/Core/ReaderBookQuestion.swift` (input/plan/prompt/note/result validation).
- Create `Sources/Core/ReaderBookQuestioner.swift` (owned serial question coordination and cache).
- Create `Sources/Core/ReaderBookQuestionCodex.swift` (prompt/schema/provider).
- Modify `Sources/Core/ReaderCodex.swift` only to share typed-schema JSON transport with unchanged summary callers.
- Create `Tests/ReaderBookQuestions/main.swift`, `test-reader-book-questions.sh` with an explicit Core source list. Modify existing focused test scripts only if an actual added source dependency requires it.
- Existing book/source contracts are consumed unchanged. If a narrow extraction of shared planning is necessary, report it before changing its API.

**Interfaces produced (additional private helpers allowed):**

```swift
struct ReaderBookAnswer: Codable, Sendable {
    enum Status: String, Codable, Sendable { case supported, insufficient }
    let status: Status
    let answer: String
    let points: [ReaderPoint]
    var citedIDs: [Int] { Array(Set(points.flatMap(\.sourceIDs))).sorted() }
    func validated(sourceIDs: [Int]) throws -> ReaderBookAnswer
}
struct ReaderBookQuestionPlan: Sendable {
    let documentID: String
    let unitIDs: [Int]
    let question: String
    let language: String
    let chunks: [ReaderBookChunk]
    let estimatedRequests: Int
    static func make(document: ReaderBookDocument, unitIDs: [Int], question: String,
                     language: String) throws -> ReaderBookQuestionPlan
}
struct ReaderBookQuestionPrompt: Sendable {
    let question: String
    let language: String
    let sources: [ReaderBookPromptItem]
    let notes: [ReaderBookAnswer]
    var isReduction: Bool { !notes.isEmpty }
    var sourceIDs: [Int] {
        isReduction ? Array(Set(notes.flatMap(\.citedIDs))).sorted() : sources.flatMap(\.sourceIDs)
    }
    func validatedData() throws -> Data
}
protocol ReaderBookQuestionGenerating: Sendable {
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer
}
struct ReaderBookQuestionChunkResult: Sendable {
    let chunk: ReaderBookChunk
    let note: ReaderBookAnswer
}
struct ReaderBookQuestionResult: Sendable {
    let documentID: String
    let unitIDs: [Int]
    let question: String
    let language: String
    let chunks: [ReaderBookQuestionChunkResult]
    let answer: ReaderBookAnswer?
    var isComplete: Bool { answer != nil }
    func validated(plan: ReaderBookQuestionPlan) throws -> ReaderBookQuestionResult
}
struct ReaderBookQuestionProgress: Sendable {
    let completedRequests: Int
    let estimatedRequests: Int
    let stage: String
    let partial: ReaderBookQuestionResult
}
```

Coordinator `actor ReaderBookQuestioner` exposes `init(provider: any ReaderBookQuestionGenerating)`, `reset()`, and:

```swift
func answer(document: ReaderBookDocument, unitIDs: [Int], question: String, language: String,
            onProgress: @escaping @Sendable (ReaderBookQuestionProgress) async -> Void)
    async throws -> ReaderBookQuestionResult
```

`ReaderBookQuestionCodex` conforms to `ReaderBookQuestionGenerating`, with `init(executableURL: URL, timeout: TimeInterval = 90)`.

- [x] Write the focused failing tests before production code. Generate small English/Chinese book sources, including code/whitespace, missing units and enough data for multiple source chunks. Include these concrete assertions:

```swift
let plan = try ReaderBookQuestionPlan.make(document: doc, unitIDs: doc.units.map(\.id),
                                          question: "Why does the range shrink?", language: "en")
precondition(plan.chunks.flatMap(\.sourceIDs) == doc.sources.map(\.id))
precondition(plan.estimatedRequests == 2 * plan.chunks.count - 1)
let unknown = ReaderBookAnswer(status: .supported, answer: "An answer",
                              points: [.init(text: "A claim", sourceIDs: [999_999])])
precondition((try? unknown.validated(sourceIDs: [1])) == nil)
let missing = ReaderBookAnswer(status: .insufficient, answer: "The supplied text does not answer this.", points: [])
_ = try missing.validated(sourceIDs: [])
```

Run `./test-reader-book-questions.sh`; record the expected missing-contract RED result.

- [x] Implement validation and planning. Reuse `ReaderBookPlan.make` for ordered exact source coverage and the finite chunk bound; validate the question/language and each complete encoded leaf request before launch. Check actual UTF-8 bytes, JSON escaping, no NUL and nonempty readable selection. Supported notes require 1–20 nonblank cited points; insufficient notes permit 0–20 but validate every provided citation. Deduplicate/validate IDs rather than silently accepting invalid IDs. Validate total encoded note/answer size. A reduction has 2–4 notes, no raw sources; a leaf has nonempty ordered raw sources, no notes. Allow legitimate whitespace-only split source blocks as the existing book pipeline does. Result validation verifies ordered unique completed chunks against the plan; an overall answer requires all planned chunks and cites only IDs carried by their notes.
- [x] Implement question-specific serial coordination. Hold running admission across provider and progress awaits. Use generation invalidation on reset and check cancellation/generation before caching a provider result, after callbacks and before return. Reuse only compatible completed exact prompts. Retain partial leaves after failures/cancel without manufacturing a final answer. A single leaf is already its final answer. Reduce multiple notes deterministically in groups of up to four within the full 80,000-byte payload; at least two notes must fit to make progress, verified by the 8,000-byte note/2,000-byte query limits and worst-escaping tests. One carried singleton makes no request. Enforce the runtime request ceiling in addition to preflight. Counts include reused completed work and are labelled as steps in UI, not newly charged requests.
- [x] Narrowly refactor transport: keep `ReaderCodex.execute(prompt:) async throws -> ReaderSummary` behavior and schema; add internal `executeJSON(prompt: String, schema: String) async throws -> Data`. The same existing run/cancel/process-group/temporary-file/output-limit code serves both wrappers, without duplication or weaker flags. Summary wrappers decode/validate as before. Question provider supplies a fixed strict schema for `status`, `answer`, `points`; validates exact source membership and size after decoding. Prompt supplies question as the requested task, sources/notes as data, scope limits and no external information. Require insufficient evidence/qualifications when appropriate; reduction preserves disagreement. Ask never executes tools or embedded book code.
- [x] Complete focused coordinator/provider tests: supported, all-insufficient, mixed/conflicting notes, illegal reduction citations, multiple reduction levels, exact byte/source coverage, one-leaf request count, repeated retry with no extra completed-leaf requests, changed question/language/scope/document/version invalidation, reset during await, concurrent admission, cancellation/failure and useful partials. Fake CLI verifies question schema/flags/output validation and temporary/process cleanup. Use assertion-bearing fixtures rather than mirroring implementation.
- [x] Run `./test-reader-book-questions.sh`, `./test-reader-books-summary.sh`, `./test-reader.sh`; record commands, exit codes and relevant results. Inspect diff, commit task files only, write `.superpowers/sdd/questions-task-1-report.md` including RED/GREEN evidence, self-review findings, exact interfaces and concerns. Request task review before Task 2.

## Task 2: Native Ask session, controller admission and isolated preview

**Files owned:**
- Create `Sources/App/ReaderBookQuestionModel.swift`, `ReaderBookQuestionView.swift`, `ReaderBookQuestionPreview.swift`.
- Modify `ReaderModel.swift` only for pending-cleanup visibility used by controller admission; preserve existing reader behavior. Modify `ReaderBookModel.swift`, `ReaderBookView.swift`, `ReaderWorkspaceView.swift`, `ReaderController.swift`, `ReaderBookPreview.swift`, `Main.swift` and only affected existing Reader preview callers.
- Create `Tests/ReaderBookQuestionModel/main.swift`, `test-reader-book-question-model.sh`.
- Modify `Tests/ReaderShutdown/main.swift` and its runner only as needed for real owned-question shutdown coverage; modify existing native/book/library tests only for necessary initializer/source-list compatibility.
- Do not change Core contracts/store schemas/build version; coordinate interface corrections with root.

**Interfaces consumed:** All Task 1 types/signatures. `ReaderBookModel` owns one question session model and provides an optional injected question provider so existing fake-preview initializers remain source compatible and never choose real Codex implicitly. `ReaderController` resolves production question provider from the same existing CLI candidate paths and accepts an explicit injected question provider for tests.

**Native boundary:** `@MainActor ReaderBookQuestionModel` has `init(provider: any ReaderBookQuestionGenerating)`, published read-only `question: String`, `plan: ReaderBookQuestionPlan?`, `result: ReaderBookQuestionResult?`, `error: String?`, `progress: ReaderBookQuestionProgress?`, and `isBusy: Bool`. It exposes `updateQuestion(_ value: String)`, `configure(document: ReaderBookDocument?, unitIDs: [Int], language: String, sessionID: UUID)`, `ask()` (also compatible Retry), `cancel()`, `beginShutdown()`, `shutdown() async`, and `copyText() -> String?`. Additional cached preflight/whole-book estimate properties are allowed and documented in the report. `ReaderBookModel.questions` owns this model; question-provider injection is optional with an unavailable provider default, never implicit real inference. Book methods synchronously configure/reset the child session on document/scope/language changes, including same-document saved reopening. Do not rely solely on asynchronous view `onChange` for invalidation. Reuse cached document identity and planning rather than hash/encode the full document every SwiftUI body update.

- [x] Add failing native model/controller tests with fake providers/extractors and synthetic books. Include explicit-action and summary preservation checks:

```swift
actor CountingQuestionProvider: ReaderBookQuestionGenerating {
    private(set) var calls = 0
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
        calls += 1
        return .init(status: .supported, answer: "The range halves.",
                     points: [.init(text: "The sorted interval becomes smaller.", sourceIDs: [prompt.sourceIDs[0]])])
    }
}
let provider = CountingQuestionProvider()
let doc = ReaderBookPreview.document()
let session = ReaderBookQuestionModel(provider: provider)
session.configure(document: doc, unitIDs: [1], language: "en", sessionID: UUID())
session.updateQuestion("Why does the range shrink?")
let before = await provider.calls
precondition(before == 0 && session.result == nil && session.plan != nil)
session.ask()
let deadline = ContinuousClock.now + .seconds(5)
while session.isBusy && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
precondition(!session.isBusy, "Question did not finish within the fixture deadline")
precondition(session.result?.isComplete == true)
precondition(session.result?.answer?.citedIDs == [1])
```

Also prove Library reopen/import reset Q&A synchronously and make no provider calls; question edits/pane changes leave an existing summary's encoded value and Save feedback unchanged.

- [x] Implement the session model around `ReaderBookQuestioner` using the existing owned-task pattern. Preserve current summary on question edits and pane switches. Changing source/scope/language invalidates Q&A; exact compatible Retry can reuse completed steps only before a session reset. Cancel retains useful partials, clears busy only after owned cleanup, and cannot publish stale callbacks. A queued fresh job cancelled before reset must not accidentally reuse a previous session's cache. Keep question field unchanged on recoverable provider errors. No filesystem persistence or pasteboard write except explicit Copy action.
- [x] Expose narrow pending-work state from `ReaderOwnedWork` (currently declared in `ReaderModel.swift`) and existing reader/book models as needed so question starts also respect cancelled capture/reader/summary jobs still cleaning up. Preserve existing cancel semantics and do not broadly refactor the reader. Wire controller-level guards for Ask selection, Ask book, summary starts/retries, import/open, media/reader starts, capture/inbox admission and shutdown. Use one combined book-work admission predicate, including question cleanup. Starting Ask book selects all only after admission and uses the stored question. New questions cannot overlap retired question cleanup or summary/import work. After cancel, pending cleanup still prevents new cross-workflow inference. Existing reader cancel/retry behavior remains compatible: ordinary Selection/Clipboard/Screen replacements keep their existing cancellation behavior, and read-only inbox count/arrival observation continues during ordinary inference. The additional pending-work checks protect book Summary/Ask/import/Open against existing reader/capture cleanup, and protect ordinary reader starts against book/question pending work; they do not impose a new ordinary-reader replacement policy. Every owned question task is cancelled before shutdown awaits; test after-parent-exit process/temp cleanup.
- [x] Add Summary/Ask controls in Book Reader; no inference on switching. Keep title/scope/language and coverage shared, with Ask question field and its own request estimate, progress/cancel/retry, source reveal and Copy answer. Suppress generic summary estimate/actions in Ask so limits are clear. Show the whole-book question estimate before Ask book; over-limit selections give narrower-scope guidance. Disable inappropriate work controls while busy but keep Cancel usable. Existing Save remains in Summary and never claims Q&A was saved. Keep answer-mode selected while navigating Library and back unless a newly imported/reopened book resets session. Allow asking without summarizing first.
- [x] Answer rendering displays supported/insufficient status, each cited point with revealable original source text/location, a clear extracted/missing coverage note, and multi-chunk synthesis disclosure. Partial work is labelled as incomplete evidence, not a final answer. Copy includes question, selection, language, answer/evidence, coverage and cited original passages; copied text never presents partial work as complete. Use English/Chinese wrapping, keyboard-visible controls, Command-V and readable layout within the existing panel. Consult the impeccable skill for native product UI review; preserve the existing style rather than redesigning the reader.
- [x] Add `--render-questions <directory>` with synthetic import/empty-question/selection/supported/insufficient/partial/progress/error and long Chinese answer states. Add `--reader-questions-preview` using generated fixture files, fake providers, isolated stores/preferences, no inbox/account/capture. Reuse the existing generated-book chooser boundary; fake scenarios support a one-time failure and long enough cancellation pause. Expose synthetic scenarios through question text containing documented fixture markers, never through production behavior. Keep existing render/preview modes compatible.
- [x] Run `./test-reader-book-question-model.sh`, `./test-reader-books-model.sh`, `./test-reader-library-model.sh`, `./test-reader-native.sh`, `./test-reader-shutdown.sh` with normal macOS process access if required. Record commands/results and distinguish sandbox issues from assertions. Inspect diff, commit scoped files and write `.superpowers/sdd/questions-task-2-report.md` with RED/GREEN, native model contracts and preview instructions. Request task review.

## Task 3: Whole-stage verification, review and delivery (root)

**Files owned:** `build.sh` version only, root/native AGENTS only for new durable rules, README/reader guides/status, this plan/spec, optional synthetic screenshot in `docs/images/`.

- [x] Update version to 0.12.0/build29. Record explicit Ask/session-only semantics in guidance and user docs. Keep stage status and recovery ledger current after each clean task review.
- [x] Run existing aggregate `./test.sh` once on stable runtime inputs. Required scoped suites are covered by the task reports; repeat only for later source changes or concrete unanswered concerns. Ensure standalone extraction script still compiles after new files by using existing explicit extraction inputs.
- [x] Run a tiny synthetic live question-provider smoke if transport changes require it: English sources/Chinese question, supported and insufficient responses, actual original citation validation. Do not use personal content. Keep real provider evidence separate from deterministic tests and native UI.
- [x] Build `./build.sh dist/questions-preview`, verify deep/strict signature, version, resource equality and unchanged vendored provenance. Capture source fingerprints so artifacts can be matched to runtime code. Render new question states and affected existing Book/Reader states; inspect for clipping and unclear scope/status.
- [x] Exercise the visible isolated preview: import without AI, Summary/Ask switch without summary loss, Command-V question, chapter question/citations, Chinese output, Copy including original passages, insufficient-evidence state, cancel/partial/retry, editing invalidation and saved reopen clearing Q&A. Confirm no Q&A stored and gracefully quit the owned preview. Preserve user's normal Books app.
- [ ] Obtain final whole-stage review from base `1aa9634`, using a generated diff file, approved spec, plan and task/root reports. Resolve material findings in one scoped correction wave with affected tests and re-review. Do not merge or push.
- [ ] Package sibling `Catecho-Book-Questions.zip`; verify archive integrity, executable equality and SHA-256. Complete checkboxes and stage status. Commit docs, verify clean Git, give the user preview/guide links and concise test directions. Leave the working Books app intact until a user-requested switch.
