# Detailed translation stage status

Updated: 2026-10-31. Base: `73750ad`. Branch: `feat/reader-detailed-translation`; existing isolated worktree.

The user requested detailed right-click translation while reading PDFs/articles and selected **Chrome articles + Preview PDFs**. Proposed: a Chrome selection command plus a native macOS Service, opening one Codex-powered Catecho translation/explanation panel.

## Resume here

The user approved the [design](../superpowers/specs/2026-10-31-reader-detailed-translation-design.md) and implementation on 2026-10-31. Execute the first unfinished task in the [implementation plan](../superpowers/plans/2026-10-31-reader-detailed-translation.md), with component and final review. No runtime change, build, registration or app switch has occurred yet. Do not repeat completed Books/Questions development. Book Q&A remains delivered and ready for user testing as recorded in [QUESTIONS-STATUS.md](QUESTIONS-STATUS.md).

## Discovery checklist

- [x] Inspect current source, guidance, status and completed-stage history.
- [x] Confirm the first supported apps with the user.
- [x] Compare a combined Chrome/Service approach with browser-only and shortcut-only alternatives.
- [x] Record a bounded design, source links and self-review.
- [x] Obtain written-design approval.
- [x] Create the implementation plan after approval.
- [ ] Implement and verify Tasks 1–4.

Confirmed reusable pieces: Chrome `contextMenus` and native messaging; private inbox; restricted `ReaderCodex.executeJSON`; native panel styling and owned cleanup. Needed additions: translation contract/provider/session/UI, explicit typed request dispatch, and macOS Service advertising/handler. Existing Apple snippet translation does not provide this workflow.

No product behavior or permission setting changed. macOS Service menu availability and Chrome/Preview end-to-end behavior are proposed acceptance checks, not already verified results.
