# Book questions proposal status

Date: 2026-10-30 (Asia/Shanghai). Discovery base: `2c06982`; existing isolated Catecho checkout. Design proposal only; no question feature has been implemented or packaged.

## Resume here

The user accepted PDF and EPUB reading and asked to continue the plan. All explicitly ordered reader milestones are complete. The prior book spec lists further research features without selecting their order. The recommended next increment is single-question, cited answers about the open book, using the same native interface and restricted Codex backend. Alternatives are scanned-PDF OCR or local library export/backup; neither is selected.

Read the [proposed design](../superpowers/specs/2026-10-30-reader-book-questions-design.md). It is awaiting user approval, including its whole-book request cost and session-only answer scope. There is no implementation plan yet. After approval, record the decision, write the task plan, then implement with focused verification. Do not restart completed text/media/library/book work.

## Evidence and boundaries

- Inspected `AGENTS.md`, native guidance, all relevant stage status/specs, and the current book model, view, planner, provider and storage contracts.
- Existing imported and saved books retain original extracted passages and page/section locations. Question answering can operate without rereading the source file or generating a summary first.
- Existing `ReaderCodex.execute(prompt:)` owns restricted CLI execution but returns a fixed summary schema. A question-specific response contract needs a narrow transport adaptation; reusing the process boundary does not mean the feature already exists.
- Existing summary caches are question-independent. They must not be reused as question-specific evidence caches.
- Existing book/library schemas and stored results will remain unchanged in the proposed increment. Q&A is transient, with explicit Copy answer; persistent chats and saving Q&A need a separate design.
- The user's Books preview stays running and unchanged. No app switch, new dependencies, server/account configuration, code changes, push, merge or Applications replacement occurred during discovery.

## Design preparation checklist

- [x] Review project state, approved scope and recent completion evidence.
- [x] Record the user's PDF/EPUB acceptance separately from automated verification.
- [x] Compare implementation approaches and prepare a bounded proposal using existing interfaces.
- [x] Self-review the proposal for unclear scope, coverage/citation claims, persistence and cancellation behavior.
- [ ] Obtain the user's choice/approval of the proposed next increment.
- [ ] Write the implementation plan after approval.

No application tests were rerun for this documentation-only update. All 17 relative Markdown links in the four changed documents resolve, `git diff --check` passes, and self-review confirmed that the proposal is distinguished from delivered behavior. No unfinished placeholder was found in the proposed spec.
