# Book reading stage status

Started 2026-10-29 (Asia/Shanghai). Base `1a804bf`; branch `feat/reader-books`, using the existing isolated checkout. User approved native architecture; implementation is starting.

The user reports Save and Library working and requested continuation. The media design records the original sequence as text capture, BiliNote media, saved library, then Open Notebook full-book research. The library is accepted; do not restart it or re-run completed permission/video tests.

## Current decision

Research compared a native Catecho book workflow, a complete Open Notebook deployment, and using Open Notebook only for extraction. Approved product design: [local book reader](../superpowers/specs/2026-10-29-reader-books-design.md). The user selected “Native Catecho books (Recommended)” on 2026-10-29. This authorizes the native PDF/EPUB, Codex and local book-library workflow instead of installing a full Open Notebook server.

Open Notebook's documented default requires a database/app worker deployment and model configuration. Its content-core dependency includes PDF/EPUB extraction but also broader network/provider/document dependencies. The proposed native route uses PDFKit plus an established archive library for EPUB, keeps the signed-in Catecho Codex backend, and avoids running a separate research server. No claim of Open Notebook code reuse is made.

## Next action

Execute the [implementation plan](../superpowers/plans/2026-10-29-reader-books.md) task by task with reviews. Task 1 is source contracts and owned extraction with pinned ZIPFoundation. Keep `dist/library-preview` and the user's running app intact; future builds go to `dist/books-preview`. Do not inspect the user's saved reading files or personal books to test. No server, models, dependencies, credentials or broad permissions have been installed or changed in this research step.

Sources and alternatives are recorded once in the design. Research and source inspection alone are not implemented or verified book extraction; record task/build acceptance below as it completes.
