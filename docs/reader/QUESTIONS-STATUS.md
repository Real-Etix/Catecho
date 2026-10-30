# Book questions stage status

Date: 2026-10-30 (Asia/Shanghai). Discovery base: `2c06982`; existing isolated Catecho checkout. Implementation base: `1aa9634`; branch `feat/reader-book-questions`. User approved cited book Q&A on 2026-10-30. Implementation and root acceptance complete; final whole-stage review and archive pending.

## Resume here

The user accepted PDF and EPUB reading and asked to continue the plan. All explicitly ordered reader milestones are complete. The prior book spec lists further research features without selecting their order. The user-approved next increment is single-question, cited answers about the open book, using the same native interface and restricted Codex backend. Alternatives are scanned-PDF OCR or local library export/backup; neither is selected.

Read the [approved design](../superpowers/specs/2026-10-30-reader-book-questions-design.md) and [task plan](../superpowers/plans/2026-10-30-reader-book-questions.md). The user approved the whole-book request estimate and session-only answer scope. Execute the first unfinished task with component and whole-stage review. Do not restart completed text/media/library/book work.

## Evidence and boundaries

Baseline `./test-reader-books-summary.sh` passes at `c16b0d2`. Work uses the existing linked worktree; no new worktree or dependency setup was needed. The approved task plan/spec/status are committed at `c16b0d2`.

| Task | State | Evidence |
| --- | --- | --- |
| 1. Question contracts/coordinator/provider | Complete at `d067a5a`; spec compliant / quality approved | Focused question suite, existing summary suite and isolated reader regression pass; four-request synthetic real Codex smoke passes |
| 2. Native Ask workflow and shutdown | Complete at `91612b6` + `e60d02f`; re-review approved | Question model 6 groups, books 11, library 7, native 4, shutdown runtime and process audit pass |
| 3. Whole-stage verification/delivery | Final review and packaging | Aggregate 318 PASS records; optimized 0.12.0/build29 signed build, 33 rendered states and visible synthetic acceptance pass |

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

Aggregate `./test.sh` exited 0 with 318 PASS records and no warning/error/FAIL text. All 72 recorded Core/Radio test-source and script hashes remained unchanged throughout the run while native Reader work proceeded separately. The final optimized `dist/questions-preview/Catecho.app` build at runtime commit `e60d02f` plus version 0.12.0/build29 exited 0. All 139 recorded build input hashes match; deep/strict signature, 17 bundled resource comparisons and 25 ZIPFoundation provenance hashes pass. No Python cache is bundled.

Nine Questions, twelve Books and twelve Reader states rendered successfully; all final contact sheets were inspected. Visible isolated acceptance verified EPUB import without AI, chapter questions with original code whitespace, Command-V, Copy, insufficient evidence, a recoverable error and Retry, whole-book Chinese output, Cancel retaining three of five passages followed by Retry completing five of five, summary/Save preservation across pane switches, and saved-book reopen clearing Q&A without inference. A PDF question limited to physical page 2 checked one passage and cited only original source 2/page 2. The owned synthetic preview quit cleanly (exit 0). These use generated content, fake providers and isolated stores; user-operated acceptance of this new Q&A stage remains separate.
