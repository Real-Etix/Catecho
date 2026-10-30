# Book questions stage status

Updated: 2026-10-31 (Asia/Shanghai). Discovery base: `2c06982`; existing isolated Catecho checkout. Implementation base: `1aa9634`; branch `feat/reader-book-questions`. User approved cited book Q&A on 2026-10-30. Implementation, verification and delivery complete. Whole-stage review approved at `a9d2851`; ready for user-operated Q&A testing.

## Resume here

The user accepted PDF and EPUB reading and asked to continue the plan. All explicitly ordered reader milestones are complete. The prior book spec lists further research features without selecting their order. The user-approved next increment is single-question, cited answers about the open book, using the same native interface and restricted Codex backend. Alternatives are scanned-PDF OCR or local library export/backup; neither is selected.

Read the [approved design](../superpowers/specs/2026-10-30-reader-book-questions-design.md) and [task plan](../superpowers/plans/2026-10-30-reader-book-questions.md). The user approved the whole-book request estimate and session-only answer scope. All implementation tasks are complete. Await the user’s Q&A testing feedback; do not start another feature stage or repeat completed text/media/library/book work.

## Evidence and boundaries

Baseline `./test-reader-books-summary.sh` passes at `c16b0d2`. Work uses the existing linked worktree; no new worktree or dependency setup was needed. The approved task plan/spec/status are committed at `c16b0d2`.

| Task | State | Evidence |
| --- | --- | --- |
| 1. Question contracts/coordinator/provider | Complete at `d067a5a`; spec compliant / quality approved | Focused question suite, existing summary suite and isolated reader regression pass; four-request synthetic real Codex smoke passes |
| 2. Native Ask workflow and shutdown | Complete at `91612b6` + `e60d02f`; re-review approved | Question model 6 groups, books 11, library 7, native 4, shutdown runtime and process audit pass |
| 3. Whole-stage verification/delivery | Complete | Full-stage review approved at `a9d2851`; refreshed optimized build/signature, 33 renders, visible Library admission and ZIP checks pass |

- Inspected `AGENTS.md`, native guidance, all relevant stage status/specs, and the current book model, view, planner, provider and storage contracts.
- Existing imported and saved books retain original extracted passages and page/section locations. Question answering can operate without rereading the source file or generating a summary first.
- `ReaderCodex.execute(prompt:)` keeps its summary schema; the new internal `executeJSON(prompt:schema:)` shares its restricted process boundary with the question provider. No additional process implementation, flags or authentication mode were introduced.
- Existing summary caches are question-independent. They must not be reused as question-specific evidence caches.
- Existing book/library schemas and stored results remain unchanged in this increment. Q&A is transient, with explicit Copy answer; persistent chats and saving Q&A need a separate design.
- The user's Books preview stays running and unchanged. No app switch, new dependencies, server/account configuration, code changes, push, merge or Applications replacement occurred during discovery.

## Design preparation checklist

- [x] Review project state, approved scope and recent completion evidence.
- [x] Record the user's PDF/EPUB acceptance separately from automated verification.
- [x] Compare implementation approaches and prepare a bounded proposal using existing interfaces.
- [x] Self-review the proposal for unclear scope, coverage/citation claims, persistence and cancellation behavior.
- [x] Obtain the user's choice/approval of the proposed next increment.
- [x] Write the implementation plan after approval.

The initial discovery update was documentation-only: its 17 relative Markdown links resolved and its diff checks passed. Implementation verification follows below and remains distinct from that earlier design review.

## Core verification and review notes

The real restricted Codex smoke at `d067a5a` used two short generated English algorithm sections and a Chinese question: two leaves and one reduction returned a supported Chinese answer with valid original citations. A separate one-leaf question unsupported by the text returned insufficient evidence. Four planned requests; exit 0. This is backend evidence, not native UI acceptance.

Existing extraction regression passes all 11 groups with normal macOS process access. The initial sandbox run reached its unchanged `/bin/ps` cleanup audit and failed with EPERM; no extraction code changed. The existing reader regression had one startup-timing failure when run concurrently with compiles/tests, then passed alone. Both runs remain recorded in the Task 1 report; no production change was made to hide that timing limitation.

Task 1 review found no Critical/Important issue. Its new-test polling deadline observation was corrected in `e60d02f`; the existing reader-fixture timing limitation remains recorded above. Task 2 re-review approved `e60d02f` after fixing observable cleanup completion and progress wording. Regression observers now receive reader/summary/question final drainage without unrelated edits; counters label reused work as steps and preflight estimates as AI requests.

Aggregate `./test.sh` exited 0 with 318 PASS records and no warning/error/FAIL text. All 72 recorded Core/Radio test-source and script hashes remained unchanged throughout the run while native Reader work proceeded separately. The initial accepted optimized `dist/questions-preview/Catecho.app` build at runtime commit `e60d02f` plus version 0.12.0/build29 exited 0; the final refresh at `a9d2851` is recorded below. All 139 recorded build input hashes match; deep/strict signature, 17 bundled resource comparisons and 25 ZIPFoundation provenance hashes pass. No Python cache is bundled.

Nine Questions, twelve Books and twelve Reader states rendered successfully; all final contact sheets were inspected. Visible isolated acceptance verified EPUB import without AI, chapter questions with original code whitespace, Command-V, Copy, insufficient evidence, a recoverable error and Retry, whole-book Chinese output, Cancel retaining three of five passages followed by Retry completing five of five, summary/Save preservation across pane switches, and saved-book reopen clearing Q&A without inference. A PDF question limited to physical page 2 checked one passage and cited only original source 2/page 2. The owned synthetic preview quit cleanly (exit 0). These use generated content, fake providers and isolated stores; user-operated acceptance of this new Q&A stage remains separate.

## Whole-stage review correction

The full `1aa9634..865876d` review found no Critical/Important issues and two minor presentation gaps. Both were corrected at `a9d2851`: Books Library Open now shares its pending-work predicate across guidance, disabled rows and guarded callbacks; copied partial evidence no longer claims a completed synthesis. Each regression failed before its correction. The final question-model suite passes seven groups, and the covering Books-model suite passes ten. Re-review reports **Spec Pass / Quality Approved**, with no remaining findings. Core, extraction, controller and storage behavior are unchanged by this correction.

## Final artifact and local handoff

The optimized build at `a9d2851` exited 0 (`questions-build-reviewed.log`). All 139 build input fingerprints match; deep/strict signature passes; 17 bundled resources match source and all 25 ZIPFoundation upstream hashes match. The regenerated nine Questions, twelve Books and twelve Reader renders are pixel-identical to the inspected prior set; all three refreshed contact sheets were inspected.

A fresh visible synthetic session verified that Library displays finish/cancel guidance and disables saved-book Open during a slow question, then removes that guidance and re-enables Open automatically on completion. The owned preview quit cleanly (exit 0). The multi-leaf partial Copy correction is covered by the failing-before/passing-after model regression. No personal books, normal library or live account were used for these native checks.

- App: `dist/questions-preview/Catecho.app`, version **0.12.0 / build 29**.
- Archive: sibling `../Catecho-Book-Questions.zip`; ZIP integrity passes, all 20 bundle files match the verified app, executable mode preserved.
- Archive SHA-256: `c687ce93e3b97ec5bb48df078adf4f79a12547162f8fd8cb67963a471f3ffcc1`.
- Source stays on `feat/reader-book-questions` in the existing worktree. No merge, push or Applications replacement.
- The normal Books preview was left intact; only owned synthetic Questions preview processes were launched and quit.

To test, quit the currently running Catecho, open the Questions preview app, choose **Context Reader → Book… → Ask**, select a chapter or physical page range, enter an English or Chinese question, and choose **Ask selection**. Check original citations, Copy, Cancel/Retry and saved-book reopening. Whole-book Ask is available after reviewing its estimate. This is a request for user-operated acceptance, not a claim it has occurred. [Usage and limitations](QUESTIONS.md).
