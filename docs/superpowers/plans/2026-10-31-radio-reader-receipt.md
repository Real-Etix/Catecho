# Radio receipt and integrated Reader Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Ship the approved native radio Reader mode, short thermal receipt and one expanded Reader for summaries, books/Q&A, translation and Library.

**Architecture:** Keep existing typed models, stores, admission and backend implementations. Add an observable presentation coordinator and immutable result snapshots; route the existing controller into one retained, resizable workspace. Compose focused radio display/receipt components and calculate attached placement independently of the saved edge anchor.

**Tech Stack:** SwiftUI/AppKit, Combine, macOS 14+, existing Swift fixture executables and shell build scripts.

Approved design: `docs/superpowers/specs/2026-10-31-radio-reader-receipt-design.md`. Native base: `96164b7`. User approved the centered receipt and implementation on 2026-10-31. The HTML is visual reference only. Existing linked worktree/branch `feat/radio-reader-receipt` is suitable; no new worktree required.

## Global Constraints

- Native SwiftUI/AppKit on macOS 14+, retaining bundle/executable identity, feed/settings/usage/edge behavior and Classic/Flat styling.
- Existing typed models remain authoritative. No new inference for receipt generation, mode changes, navigation, Expand, Library Open or animation. Capture and inference require explicit actions.
- Preserve typed summary/translation queues, busy admission, retired cleanup and graceful shutdown. Library navigation and closing the expanded window must not cancel work.
- Receipt text, source identity, actual result language, scope, citations, completeness and copy/save payload change atomically. Keep the previous snapshot while a new request runs or fails; do not relabel old results with staged language/scope.
- Save remains explicit for readings and book summaries. Q&A and translation stay session-only. Copy uses the complete result, never the shortened receipt preview. Preserve source IDs and code whitespace.
- Keep the 350 × 392 radio body. Center approximately 286-point paper inside a 308 × 12 opening; paper and animation clip begin at its vertical midpoint. Draw cavity behind paper and a separate one-point contact lip above it. No plastic gap or blurred shadow across the joint.
- New ready results feed for 1.8 seconds at constant speed; Reduce Motion is instant. Existing-result reveal, Library Open, settings and mode changes do not replay. Expand remains available during motion.
- Receipt body previews at most five lines, paper at most 320 points, reserve about 40 points for the action row below paper. Below 170 points of available paper space use a compact strip; if that cannot fit use Open result in the display. Clamp to visibleFrame without overwriting the saved edge anchor.
- One resizable expanded Reader, initially about 620 × 690, with persistent navigation/scope/question state, readable prose, exact citation navigation and accessible controls. New shared controls use existing English/Simplified/Traditional Chinese UI localization.
- Tests/previews use synthetic content, isolated preferences and memory/temporary stores. Do not activate or quit the user's running app, read personal material, call a live provider, change extension setup or grant permissions for this implementation.

## Shared interfaces and ownership

`ReaderPresentationModel` is owned once by `ReaderController` and observed by the workspace and radio. It owns presentation only: `mode: .feed/.reader`, `destination: .summary/.book/.translation/.library`, `libraryCategory: .readings/.books`, current immutable `receipt`, print revision and navigation/source-focus state. It observes the existing reader, book/questions and translation models; it does not launch jobs. It exposes route methods and a presentation-change callback for the AppKit coordinator. A saved-result restore is explicitly marked non-printing. In-flight work must remain distinguishable from a visible previous result.

`ReaderReceiptSnapshot` carries a stable result identity, typed kind, title, actual language, scope, preview, original source references, completeness, complete copy payload and a typed save payload for readings/books only. Retain the source document/result needed to Expand an older snapshot safely when the authoritative model has moved to another request. No duplicate persistence format. Model-specific adapters live beside the snapshot, not in RadioView.

`ReaderReceiptLayout` is a deterministic geometry value used by both rendering and window placement. It returns presentation frame, paper height/style and origin/clip/contact positions. Use the existing `RadioPlacement` clamp semantics and preserve original anchors. This may live in `Sources/App` because the current test toolchain includes AppKit.

`ReaderController` keeps its capture/service/hotkey/public method names. Add a single retained presentation model, a `requestReveal` callback for the radio, a `radioFrame` closure for expanded placement, `showExpanded(destination:)`, `showLibrary()`, `expandReceipt()`, `copyReceipt()` and `saveReceipt()` entry points. Legacy `show`/`showTranslation` route to shared presentation. Source actions may open expanded controls (books, translation), while ordinary completion reveals the radio receipt. Existing standalone fixture paths remain supported with default parameters.

`RadioView` gains an optional Reader presentation/controller action bundle so legacy feed previews and callers still compile. `DesktopController` supplies it and owns actual combined panel sizing. Small dedicated Reader files hold the new display, paper and action row. New model/helper contracts may be refined within these boundaries; document exact final signatures in task reports before dependent dispatch.

## Task 1: Immutable receipts, presentation state and placement

**Files:** Create `Sources/App/ReaderReceiptSnapshot.swift`, `ReaderPresentationModel.swift`, `ReaderReceiptLayout.swift`; add focused `Tests/ReaderReceipt/main.swift` and `test-reader-receipt.sh`. Touch `ReaderModel.swift` only if actual completed-result language must be explicitly stored (never infer it from a newly staged target). No production window/view edits in this task.

- [x] Read root/native guides and the approved design. Inspect typed result/copy/save contracts and existing model tests; keep new helpers focused.
- [x] Write behavioral fixture checks first: success snapshot remains internally consistent after starting B or changing target/scope; a failed B leaves A; partial book coverage is explicit; Q&A/translation have no save payload; full copy is retained. Use generated providers/documents and existing validation rather than mocking output strings alone.
- [x] Run `./test-reader-receipt.sh` and record the meaningful missing-behavior RED result.
- [x] Implement immutable adapters and the main-actor coordinator. Use post-change observation (e.g. scheduled refresh) so `objectWillChange` never snapshots half-updated fields. Track completed identities across all lanes and distinguish saved restores from newly completed work. Do not issue requests or persist anything.
- [x] Expose explicit routing and non-printing restoration. Preserve the old snapshot during new work/errors; retain a typed detail payload for safe expansion. Snapshot save must operate on its own payload, not a newer live model.
- [x] Implement/test deterministic geometry for left/right anchors, negative-origin displays and short visible heights. Use one slot centerline for paper/clip/lip. Test the invariant `paperOriginY == slot.midY`, equal side gaps, containment of actions, and unchanged anchor after paper appears.
- [x] Run focused tests and `./test-reader-native.sh`; self-review and commit. Report exact interfaces, result identity strategy and commands/results including RED/GREEN.

## Task 2: One persistent expanded Reader and entry-point routing

**Files:** Modify `ReaderController.swift`, `ReaderWorkspaceView.swift`, `ReaderView.swift`, `ReaderBookView.swift`, `ReaderBookQuestionView.swift`, `ReaderTranslationView.swift`, `ReaderLibraryView.swift`, `ReaderBookLibraryView.swift`, `ReaderLibraryModel.swift`, `ReaderBookLibraryModel.swift`; add focused `ReaderWorkspaceState.swift`/`ReaderWorkspaceChrome.swift` if needed. Update `Sources/Core/RadioLanguage.swift` for new shared strings (pass a localization closure into Reader-only components so existing fixture compilation stays narrow). Adjust fixture compile file lists only where a new dependency is unavoidable. Add `Tests/ReaderWorkspace/main.swift` and `test-reader-workspace.sh`. Use Task 1 adapters; do not edit radio/desktop integration yet.

- [x] Read guides, Task 1 report/interfaces and approved shared-window requirements. Keep current models and public controller methods compatible with existing tests/services.
- [x] Add behavioral regressions before implementation for navigation/hide without cancellation, preserved book scope/draft, no provider calls when opening saved results/receipt snapshots, no active control takeover by waiting work, and shared summary/translation destinations. Record RED.
- [x] Create one retained workspace with shared header/source menu, destination tabs and one Library entry with Readings/Books categories. Embed content without nested independent window headers. Make child views flexible instead of fixed 470 × 650; preserve existing standalone preview behavior via explicit presentation configuration/defaults.
- [x] Preserve per-view position and local drafts by retaining view identity or putting navigation-dependent UI state in the workspace state. Remove implicit `book.cancel()`/question cancellation from Back. Opening Library, closing/expanding and tab changes are presentation actions only.
- [x] Route controller show/showTranslation, browser arrival, Service/hotkey and source choices through the presentation model. Keep selection capture before activation. Waiting requests can show counts but must not switch away from active-operation controls. Keep admission/owned work/shutdown intact.
- [x] Replace the separate translation panel with the one shared resizable panel. Initial content size 620 × 690, minimum supported scrollable size constrained to screen; place beside supplied radio frame if it fits, otherwise clamp on current visible desktop. Maintain appropriate Escape/editing/Copy/Save/Library shortcuts.
- [x] Expanded result detail uses the correct immutable receipt when live models have moved on; allow explicit access to active operation controls. Citation actions scroll to their exact original source block. Full translation precedes explanations; language target remains staged. Full book controls/coverage/Ask/Retry/estimates remain available.
- [x] Implement snapshot-specific Copy/Save and no-inference Library Open. Add snapshot-payload save overloads to the existing library models, reusing their mutation ownership/error handling; the old save(model:) APIs delegate to them. Use existing store validation; no new database/schema. New common UI strings route through `RadioLanguage`.
- [x] Run `./test-reader-workspace.sh`, `./test-reader-receipt.sh`, `./test-reader-translation-model.sh`, `./test-reader-book-question-model.sh`, `./test-reader-books-model.sh`, `./test-reader-library-model.sh`, `./test-reader-native.sh` and `./test-reader-shutdown.sh`. Run only focused tests while iterating, full listed checks once at stable task completion. Compile the app if fixtures omit UI files. Self-review, commit and report.

## Task 3: Native radio Reader mode, printed paper and combined window

**Files:** Modify `RadioView.swift`, `RadioModel.swift`, `RadioPlacement.swift`, `DesktopController.swift`, `RadioLanguage.swift`; create `ReaderRadioView.swift` and `ReaderReceiptView.swift` (and a focused action bundle helper if useful). Extend placement/receipt behavior tests. Keep feed content/settings and Codex dashboard code unchanged except minimal integration.

- [x] Read approved mockup/image and native material components. Read impeccable `reference/craft-floor.md` immediately before editing UI. Use incumbent cream/sage/ink visual identity and approved thermal receipt; no website redesign.
- [x] Add behavioral tests first for mode/source actions, preserved feed position and no extra inference, print consumption (new completion once, no replay on reveal/Library/settings), and frame changes preserving stored anchors. Record RED.
- [x] Add Feed/Reader switch inside the LCD. Reader display shows source title/scope, output target, true operation status, Source menu, Library and a contextual Read/Translate/Choose scope/Cancel/Retry/Open result action. Wire every existing source through controller methods; do not claim direct Chrome capture without companion. Feed previous/next/dial are disabled in Reader mode and keep original meanings.
- [x] Compose paper with a narrow printed masthead, compact metadata, dark monospace preview with Chinese fallback, subtle grain, rules and serrated tear. Copy/Save/Expand are outside below the paper. Translation/Q&A lack Save; references open exact detail sources. Use snapshot payloads, not live results for actions. Label a retained old receipt as previous when work changes.
- [x] Match the approved aperture precisely: 308 × 12 cavity behind 286-point paper; midpoint origin and clip; separate one-point contact lip above; equal margins. Keep the body 350 × 392. Avoid group drop-shadow or broad upper blur. Menus remain above receipt layers.
- [x] Animate newly ready paper with `.linear(duration: 1.8)` inside the aperture clip; use Reduce Motion for immediate presentation. Mark the print identity consumed once; re-hosting during reveal/settings does not replay. Expand works during animation. Render static existing receipts without delay.
- [x] Integrate combined frame through `DesktopController` with same geometry helper, preserving saved antenna anchor during clamp. Adapt paper to 320-point cap, reduced body, compact strip below 170 and LCD-only result fallback. Tuck hides paper together; settings hides/restores it without replay. Observe active screen/display changes. Expanded Reader uses supplied radio frame for placement.
- [x] Retain Escape priority, focus/accessibility labels and status announcements. New controls use UI language; result language is independent. Preserve old no-reader feed fixtures.
- [x] Run the focused receipt/workspace/native tests, `./test.sh` and build into `dist/receipt-preview` (never overwrite active translation-preview). Self-review and commit. Report any native visual acceptance still awaiting Task 4.

## Task 4: Synthetic native visual acceptance, documentation and reviewed build

**Files:** Add `Sources/App/RadioReceiptPreview.swift` (radio fixture dependency stays outside Reader-only compile globs); modify `Main.swift` with focused render/interactive preview entry points; update `build.sh` to version 0.14.0/build31, `README.md`, `docs/reader/README.md`, `RECEIPT-STATUS.md`, `STATUS.md`, and receipt usage/verification notes (reuse the root draft `docs/reader/RECEIPT.md`). Also make the narrow Task 2 review correction in `ReaderWorkspaceState.swift` and reading/book library models so unrelated Library search/removal feedback cannot masquerade as snapshot Save feedback. Add only meaningful behavioral tests needed for fixture gaps and that correction. A narrow optional fixture injection in `DesktopController.swift` is allowed to exercise the real window/placement lifecycle with an integration-disabled Reader and isolated radio model; production construction and services must remain unchanged. Root owns build/package coordination.

- [x] Fix the recorded Task 2 minor Save-feedback isolation issue with a focused regression: Save A, perform a failing Library search or removal, and verify A does not display that unrelated operation as Save feedback. Reuse library mutation ownership and avoid new persistence.
- [x] Add isolated fixture renderer/interactive preview using existing preview conventions, memory stores/preferences and generated results. Support Classic/Flat, English/Simplified/Traditional, article/video/book/partial/Q&A/translation/Library, idle/loading/error, long text/code, small-screen/compact and mid-feed. No real captures or live AI calls. Keep the helper focused; Main only dispatches.
- [x] Render stable outputs to a temporary/ignored directory and visually inspect key layouts, especially the slot at rest and mid-feed, exact reference expansion, action visibility and Chinese wrapping. Correct concrete defects; do not claim actual OS/service acceptance from synthetic fixtures.
- [x] Exercise native preview keyboard/focus, menu, Expand/collapse, Library, settings/tuck/restore and resize paths with generated content. Check source selection has no hidden inference. Verify true Reduce Motion logic deterministically if toggling global preference would affect the user.
- [x] Run relevant stable regression checks once, build `./build.sh dist/receipt-preview`, verify signature and bundle metadata/Service registration declarations. Do not activate the app or alter Chrome/native-host registration. Package a local reviewed ZIP only after review is clean.
- [x] Update durable docs with current implementation, commands/evidence, limitations, review SHAs and how to test. Remove obsolete descriptions of translation as a separate panel. Keep AGENTS rules concise; no copied diary.
- [x] Dispatch whole-stage review from native base `96164b7` with complete diff package, approved spec and the task/minor-findings ledger. Address all Important/Critical findings, run covering tests, and re-review before calling the build ready.
- [x] Deliver the native build and concise instructions with tested limitations. Preserve the current running 0.13 session; activation is a separate final action if requested/approved.

## Plan self-review

The four tasks cover snapshot integrity, navigation and capture admission, native rendering/placement and final acceptance. Typed state, no-inference navigation, atomic payloads and persistence boundaries bind every task. Task 1 defines data/geometry before Tasks 2–3 consume it; Task 4 supplies production-shaped fixtures and whole-stage review. No external service changes, new subscriptions, new persistence formats or approval-dependent implementation steps are required.

## Completion evidence

Implemented and reviewed through `fb28042`; renderer correction `2cf1020`. Final native checks and verified 0.14.0/build31 ZIP are recorded in [receipt status](../../reader/RECEIPT-STATUS.md). Normal-app activation and live/user acceptance remain separate from this completed implementation plan.
