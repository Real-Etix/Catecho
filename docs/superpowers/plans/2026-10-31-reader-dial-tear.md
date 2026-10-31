# Reader dial and tear implementation plan

> For agentic workers: use subagent-driven-development, with one implementer at a time, scoped task reviews and a final whole-stage review. User approved this design and implementation; continue through all tasks without another approval gate.

**Goal:** Implement the approved source dial, inset language control, fixed underside casing and detachable receipt, and prevent paper appearing before a return flip completes.

**Architecture:** Keep ReaderController and typed models as work owners. ReaderRadioActions adapts staged hardware controls. A small face-state coordinator gates print admission on actual completion. One casing path and a reusable receipt/action surface serve attached and detached presentations. An owned panel coordinator retains immutable snapshots; existing copy/save/expanded Reader APIs remain authoritative.

**Tech Stack:** SwiftUI/AppKit, macOS 14+, native Swift fixture tests, existing shell build scripts. No new runtime dependency.

## Global Constraints

- Source selection, navigation, hover, tearing and moving never start capture or inference. Only explicit primary actions do.
- Preserve Feed behavior, original bundle/executable identity, current operation admission/cancellation/cleanup, and saved radio anchor.
- Display and actions use immutable result language, scope, original citations and snapshot identity. Save stays explicit; Q&A/translation remain session-only.
- One fixed ivory casing geometry in idle and printing. No front black bar. Paper feeds downward from behind its underside lip.
- Hide paper/actions throughout a flip or side-drag; admit only the latest actual front completion. New results feed once for 1.8 seconds; existing receipts do not reprint. Reduce Motion is immediate.
- Synthetic tests and isolated stores/preferences only. Do not restart the user's 0.14 app, alter Chrome/Services, replace Applications, push or merge.
- Use existing branch/checkout. Narrow components, no unrelated refactors. Report RED/GREEN evidence and commit each implementation task. Root owns status/spec/plan/build version and final artifacts.

### Task 1: Staged hardware controls and completed-face admission

**Files:** Modify `Sources/App/ReaderRadioActions.swift`, `ReaderRadioView.swift`, `RadioView.swift`, `DesktopController.swift`; add focused `ReaderRadioFaceState.swift` and `ReaderLanguageControl.swift` as needed. Extend `Tests/ReaderRadio/main.swift` and relevant `RadioLanguage` localization entries. Do not implement new casing or detached panels yet.

1. Add meaningful regressions to `./test-reader-radio.sh`: stepping all sources must leave capture/backend counters at zero; explicit primary dispatch uses the staged source; existing Cancel/Retry/waiting routes still work; staged language does not mutate prior receipt. Preserve existing `chooseSource` as an explicit action or update every caller coherently.
2. Separate staged source from current operation destination. A suitable interface is `stageSource(_:)`, `stepSource(_:)`, `selectedSource`, `sourceIndex`, `sourceLabel`, `controlDestination`. A newly staged source's explicit primary action wins over old errors; active work still exposes Cancel. Avoid rerouting/clearing pending captures on a dial click. Route language staging to the selected lane, retaining valid translation targets.
3. Wire the existing dial and previous/next buttons to staging in Reader. Keep Feed callbacks intact. Replace Source Menu/output Picker with readable selected-source text and a custom inset language segment. Keep operation details and waiting captures/translations reachable through a small matching controls affordance/context menu; no lost recovery route. Localize new user-visible labels in all three interface languages.
4. Test a generation-guarded face state, e.g. `beginTransition() -> token`, `complete(token:front:)`, invalidation for drag/setup/Reduce Motion. Stale completion must not mark front ready. Root/attachment should receive a stable front-ready signal; `consumePrint` must not consume while not settled. Use SwiftUI animation completion rather than sleeping 0.58 seconds. Keep layout reserved while flipping where needed, avoiding anchor jumps. Check new pending result on back, existing receipt restored without replay, rapid transition interruption and Reduce Motion.
5. Run RED before implementation, then GREEN `./test-reader-radio.sh` with explicit PASS output. A compiler-failing missing API alone is insufficient evidence: include a behavioral failure for the original early-admission/staging problem if practical. Test with normal desktop access only if AppKit sandbox blocks execution. Commit and write the scoped report.

### Task 2: Fixed underside shell and integrated paper surface

**Files:** Modify `Sources/App/RadioMaterial.swift`, `RadioView.swift`, `ReaderReceiptView.swift`, `ReaderReceiptLayout.swift`; add narrow `ReaderReceiptSurface.swift` or casing-shape file as needed. Extend `Tests/ReaderReceipt/main.swift`, affected layout assertions in `Tests/ReaderRadio/main.swift`, and native fixture rendering in `RadioReceiptPreview.swift`/`Tests/RadioReceiptPreview/main.swift`. Preserve Task 1 face gate.

1. Inspect approved images `docs/images/reader-dial-tear-concept-v3-consistent-casing.png` and `reader-dial-tear-v3-casing-detail.png`. Use one shape for the ivory body with a shallow central raised underside, rounded shoulders and rolled lip. Same geometry in Feed/Reader and all paper states. Remove the independent black Capsule and black contact rule. Do not draw idle and printed casing separately.
2. Update layout's outlet/paper/clip/action rectangles around the unchanged 350 × 392 body. Paper root must lie behind the shell lip. A narrow contact shadow/short curved gradient may imply the downward path without a broad black band. Keep source metadata readable, existing compact/displayOnly fallback, clamped panel frame, and unchanged persisted antenna anchor.
3. Make one reusable paper-plus-tools surface: slim paper-colored full-width Copy/Save/Expand strip with subtle separators, no three floating bordered buttons. The strip is joined to and feeds with the paper; clipping must hide it before feed reaches it. Snapshot-aware callbacks work for both attached and later detached rendering. Preserve source scope, partial counts, full text Copy and per-snapshot Save feedback; omit Save on question/translation.
4. Add geometry/behavior regressions where meaningful: same shell path across idle/printing, paper root behind lip, action strip contiguous and clipped during feed, fallback metadata. Update old slot assertions intentionally, not by weakening checks. Run `./test-reader-receipt.sh`, `./test-reader-radio.sh`, `./test-radio-receipt-preview.sh` as relevant after edits freeze, showing PASS markers; render at progress 0, early/intermediate and 1 with actual native view.
5. Inspect generated PNGs for idle/printing consistency and paper contact; record paths for root. Commit and report. Do not modify build version or active app.

### Task 3: Tear gesture and snapshot-owned desktop slips

**Files:** Add `Sources/App/ReaderDetachedReceipts.swift` and `ReaderDetachedReceiptView.swift` (separate presentation state/window owner if necessary); modify `ReaderController.swift`, `ReaderRadioActions.swift`, `ReaderReceiptView.swift`/surface and narrowly `ReaderPresentationModel.swift` or `DesktopController.swift` for suppression/ownership. Add `Tests/ReaderDetachedReceipt/main.swift` and `test-reader-detached-receipt.sh`; extend `RadioReceiptPreview.swift` and its tests for isolated native interaction. Localize new strings.

1. Add RED coverage for immutable old-snapshot actions, tear threshold and no capture/save side effects. Keep all fixtures in temporary stores. `ReaderController.expandReceipt` should accept an optional snapshot as well as source ID so older-slip citations open that exact document, without replacing current attached paper or starting work.
2. Implement downward tear from a bounded top-edge/corner drag area: threshold 32 points, below-threshold/cancel leaves attached. Keep citations/action buttons usable. Add keyboard/context-menu Detach receipt. Detached window begins at corresponding on-screen paper frame, then top-edge dragging moves the panel across screens. Reuse existing safe drag infrastructure where suitable, without touching radio anchor persistence.
3. Own panels by snapshot UUID; duplicate detach raises existing window. Snapshot is immutable and strongly owned for panel lifetime. Suppress attached rendering for that snapshot without deleting canonical/expanded result. Later new snapshot attaches normally. Close clears only its window entry and does not automatically reprint; expose current result in expanded Reader even if its paper was detached. Explicit Library reopen is still allowed to restore. No automatic saving, inference, silent eviction or persistence.
4. Reuse paper/action surface with exact snapshot Copy/Save/Expand/source callbacks and matching feedback. Close control and draggable top edge must be accessible. Clamp initial/offscreen windows to available screens. Close all owned windows on Reader shutdown, keeping existing async cleanup intact and avoiding retain cycles/window delegate loss.
5. GREEN new focused suite plus `./test-reader-radio.sh`, `./test-reader-workspace.sh` and `./test-radio-receipt-preview.sh` for affected integration. Cover duplicate windows, two successive result IDs, old receipt citations and Save while new result current, question/translation no Save, close, shutdown and real native mounted drag/tear as feasible. Add synthetic fixture hooks to reproduce flip-held pending result and detached windows without real capture/provider calls. Commit and report exact fixture entry points for root.

### Task 4: Root acceptance, review and isolated handoff

**Files:** Root owns `AGENTS.md`/scoped durable rules where needed, `docs/reader/READER-CONTROLS-STATUS.md`, `STATUS.md`, `RECEIPT.md`, README, `build.sh` version values and final artifacts. Do not delegate unrelated files.

1. Update durable rules only for shared casing, face-completion admission and immutable detached snapshot ownership. Keep chronology/evidence in status, not AGENTS.
2. After task reviews, inspect real native synthetic windows: source staging then explicit action; language control; same underside before/after; flip back with pending receipt and no early paper; tear/move/copy/expand/close old slip after a new result. Include Classic/Flat, English/Simplified/Traditional, partial/book/translation and short display renders. Use isolated fixture app identity and disable Services/inboxes/hotkeys/providers.
3. Set app 0.15.0/build32; compile to `dist/reader-controls-preview`. Hash actual build inputs before/after, strict-signature check, archive test and compare archive contents. Keep active 0.14 artifact untouched. Run only additional checks justified by changed inputs; do not repeat already-covered suites without cause.
4. Whole-stage independent review uses base `267cae7` through final implementation. Bundle any findings in one fix wave, run covering tests, re-review and rebuild if runtime inputs change. Record precise remaining limitations.
5. Deliver a self-contained concise result with tested behaviors and exact new app link. Preserve branch/worktree; no activation until requested. Mark plan/status complete only when acceptance and review are complete.
