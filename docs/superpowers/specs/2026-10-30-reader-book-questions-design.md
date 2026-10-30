# Native book questions — approved design

Date: 2026-10-30 (Asia/Shanghai). Base: `2c06982`. Status: **approved by the user on 2026-10-30** ("Approve cited book Q&A"); implementation follows the linked task plan.

Implementation plan: [cited book questions](../plans/2026-10-30-reader-book-questions.md).

## Why this increment

The user has confirmed PDF and EPUB reading works. The original ordered reader milestones are complete; the prior book design left notebook questions, cross-book search, OCR and integrations for later increments. The approved next step is to let the user ask a concrete question about the currently open book in Catecho, with original page/chapter references. For example: “Explain the binary-search invariant more simply” or “How does the author compare these two algorithms?”

This recommendation uses the user's established preferences: native Catecho, local files/library, English or Chinese output, and the existing signed-in Codex backend. It does not assume approval for a new server, another provider or automatic background inference. Scanned-PDF OCR would broaden readable inputs; library export/backup would improve portability. Those are viable alternative priorities if the user prefers them.

## Approaches considered

| Approach | Benefit | Trade-off |
| --- | --- | --- |
| Question-guided reading of every extracted passage in the chosen scope — recommended | Reuses the existing source map and bounded chunk/reduction architecture; supports Chinese questions about English text without a separate retrieval service | A whole-book question may require many requests; users should normally select a chapter or page range |
| Local keyword or semantic retrieval before answering | Faster and cheaper for large books | Keyword search can miss paraphrases or cross-language evidence; semantic retrieval adds indexing and an embedding dependency; retrieved excerpts do not prove the rest of the book was checked |
| Full notebook/research server | Broader research workspace and conversation features | Separate deployment/storage/provider configuration and a much larger integration; inconsistent with the user's earlier native-first selection for this increment |

The recommended approach is a focused question workflow, not a persistent chatbot. A previous generic TLDR is not a substitute for reading the selected original passages for the new question.

## User experience

1. Import a book or open one from Library as today. Import and reopen perform no AI work. A completed TLDR is not required before asking.
2. Add a **Summary / Ask** switch inside the existing Book Reader pane. Preserve the imported document, current summary and its Save state when switching. Keep the current chapter/physical-page scope and output-language controls visible. Keep cream/ink/sage styling, keyboard access and the existing panel dimensions.
3. In **Ask**, show a multiline question field and the scope, readable/missing coverage and conservative request estimate. Support Source language, English, Simplified Chinese and Traditional Chinese as today. Source language means the language of the supplied source, not the question.
4. **Ask selection** uses the current scope. **Ask book** explicitly chooses the whole book and starts that question, with the whole-book estimate already visible alongside the action. Typing, changing scope/language, switching panes and opening the Library never start inference. Disable submit for a blank question, invalid selection, no readable text or an exceeded limit.
5. Show progress and **Cancel** while working. A supported answer presents a short direct answer and cited explanations. Each citation reveals the unchanged original passage and its PDF physical page/printed label or EPUB section locator. If the selected text does not supply an answer, show that limitation without inventing supporting citations.
6. **Copy answer** explicitly copies the question, scope, answer, coverage note and cited source passages. Existing **Save** continues to save the book and its summaries only; do not present it as saving Q&A. Ask displays that answers are kept only for the current book session. No Q&A persistence, automatic writes or stored-chat migration is included.

One question/result is active at a time. Replacing the question starts fresh only on explicit submission. Each request is standalone: prior conversational answers are not hidden context. Importing or reopening a book clears the Q&A session. Changing question, scope or language invalidates the answer and compatible retry state; existing summary invalidation rules continue to apply where scope/language changes affect that summary.

## Evidence, answers and partial work

Reuse `ReaderBookDocument` and its original IDs and locations. The proposed question plan includes every extracted source block within the selected ordered unit IDs, once, without renumbering, truncating code whitespace or silently searching only a subset. Show unreadable units separately. A whole-book answer covers extracted text, not unreadable pages, diagrams, formulas or visual frames.

For multiple chunks, each leaf request extracts concise evidence relevant to this exact question. Notes explicitly distinguish supported evidence from insufficient evidence. Reduction combines only those notes, preserving original citation IDs and uncertainty. Opposing evidence should be presented as a disagreement or qualification rather than silently discarded. A final answer is a synthesis of question-specific notes and is labelled accordingly. Even a fully processed book may provide insufficient evidence.

Each cited explanation must cite at least one original passage from its input. Validators reject unknown/out-of-scope IDs and malformed answers. An insufficient-evidence result may contain no citations; it must not claim the book lacks an answer when parts are unreadable or unprocessed. Citation membership proves provenance, not factual entailment; human inspection is still needed to judge whether a passage supports a claim.

A failed/cancelled job may display useful completed evidence labelled **Partial — not all selected text was checked**. It must not present a finished overall answer. **Retry question** reuses only compatible completed leaf/reduction work in this session. Its key includes document identity, ordered scope, the exact question, language and question-prompt version. Never reuse generic summary caches for this purpose. No retry after reopening or relaunch is promised. The UI retains the question for editing after recoverable failures.

## Architecture and limits

- Add focused Core contracts for question input, plan, evidence notes, answer, progress and validation. Reuse the original book document/source validation and safe encoding. Share or extract only the chunk-planning logic needed by both workflows; keep summary contracts compatible.
- Add a separate question coordinator/provider and session model. Both summaries and questions use the same controller-level job admission policy: no overlap with capture, import, reading, media or another book job. Disabled UI is not the only guard. Retain cancelled tasks until cleanup finishes; Quit awaits question work just as it awaits other reader jobs.
- Reuse the existing restricted Codex subprocess boundary, authentication, timeout, output limits, disabled tools/web, cancellation and temporary-file cleanup. Its current `execute(prompt:)` decodes a fixed `ReaderSummary`; adapt the internal transport narrowly to accept a validated question schema/result without duplicating process ownership. Existing callers and their schema remain compatible.
- Treat book passages and model-generated notes as untrusted data. The user's question defines the requested explanation but cannot enable tools, execute book code, request local files or broaden the supplied source scope. No external browsing or additional evidence sources are part of this feature.
- Question: nonblank, no NUL, at most 2,000 UTF-8 bytes. Reject oversize input visibly; do not silently shorten it.
- Each request's encoded data payload, including question and source/notes, remains at most 80,000 UTF-8 bytes. Source chunks target at most 48,000 bytes; compact evidence notes and final answer each remain at most 8,000 encoded bytes. Measure actual serialized payloads, including metadata and JSON escaping.
- Keep at most 256 requests per explicit question job. Preflight the conservative leaf/reduction bound before starting; for `n` leaves, allow at most `2n − 1` calls and at most 128 leaves. Reduction groups must fit the payload ceiling and make progress; prove bounds in planning tests. Do not silently drop selected text to fit. Offer a narrower chapter/page range when a plan exceeds bounds. No automatic retry or repeated background questions.
- Preserve the existing PDF/EPUB extraction and local-library limits. Q&A uses the already loaded document, not a saved-record rewrite, separate index, original-file reread or another source upload. Only the question and selected extracted text/notes go to the existing AI backend.

## Error behavior

Show actionable messages for blank/long questions, invalid/no-readable selections, oversized work, provider sign-in/timeout/failure and malformed citations. Cancel is a normal state, not a provider failure. Late responses cannot replace a newer question/document/result. Failed import or saved-book opening cannot leave a previous book's answer attached to the new document. Guard saved-book Open, cross-pane retries and shutdown admission at the controller as well as in views.

## Verification and delivery

Use generated English/Chinese algorithm passages with known page/section identities; no personal books or saved records. Tests cover exact selected-source coverage, single- and multi-chunk questions, no-evidence and conflicting-evidence fixtures, original IDs across reduction levels, payload/work bounds, malformed provider output, changed query/scope/language, partial cancel/failure/retry and stale completions. Fixtures check structural behavior; they do not establish that arbitrary model answers are factually correct.

Verify explicit-action-only behavior, existing summary preservation, Copy text, source reveal, keyboard entry/Command-V, no automatic Q&A saving, saved-book reopening and cross-pane admission in native model tests and a visible isolated preview. Extend shutdown tests to owned question work. If a real backend smoke is needed, use a tiny synthetic English/Chinese example and report it separately from fake-provider tests.

Run affected regression suites, build/sign a separate `dist/questions-preview`, inspect synthetic renders, review the whole increment and package it separately. Preserve the user's working Books app and stored library. No push, merge, Applications replacement, new Chrome permissions or new service installation is required. Update AGENTS only if a new durable rule is needed; record task/review evidence in the plan and stage status.

## Deferred scope

Persistent Q&A/chat history, Save answer, multi-book questions, questions over ordinary readings/videos, embeddings/retrieval, OCR, visual/formula understanding, export/backup and cloud/Karakeep/Open Notebook integration are later increments. This design adds one useful workflow—questions about the open book—without claiming those wider features.
