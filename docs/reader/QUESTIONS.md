# Ask about a book

Book questions use the PDF/EPUB text already open in Catecho. Start from **Reader → Source → PDF / EPUB book…**, or open a saved book through **Library → Books**. You can ask before generating a TLDR.

## Ask

1. Choose **Ask** in the Book Reader.
2. Select a chapter or physical PDF page range and choose your output language.
3. Type a question, such as “What assumption does this algorithm require?” or “用简单的话解释这个循环不变量。”
4. Check the selected coverage and estimated request count, then choose **Ask selection**. **Ask book** reads all extracted passages in the book for that question.
5. Expand the answer's citations to inspect the original passages and page/section locations. Choose **Copy answer** to copy the question, scope, answer and cited passages.

Changing a question, scope or language does not start AI. Each submitted question stands alone; earlier answers are not hidden conversation context. **Source language** follows the book's text; choose Chinese explicitly for a Chinese answer about an English book.

![Synthetic cited question answer](../images/reader-question-result.png)

## Coverage and usage

Whole-book questions can require many Codex requests. Start with a chapter or page range for focused questions. Catecho shows a conservative upper estimate before starting and rejects oversized work with narrower-scope guidance. Only the question, selected extracted passages and question-specific notes are sent to the existing Codex backend. The original PDF/EPUB is not uploaded by this workflow.

A multi-part answer combines evidence notes from the selected text. Missing/scanned pages remain missing; questions do not add OCR or visual understanding. An insufficient-evidence message means the supplied text did not establish an answer. Valid citations locate original passages; they do not guarantee the generated explanation is correct.

Questions allow at most 2,000 UTF-8 bytes. Each request's source/question data is limited to 80,000 encoded bytes, each compact note/answer to 8,000 encoded bytes, and each job to at most 256 requests. An oversized selection is never silently cut down.

## Cancel, retry and keeping an answer

**Cancel** stops the question job and waits for its owned work to finish cleaning up. Useful completed evidence can remain visible as a partial result. Partial evidence is not a completed answer, and does not establish that the rest of the selection contains no answer.

**Retry question** can reuse compatible completed work during the same book session. Editing the question, changing scope/language, importing a book or reopening a saved book invalidates that retry state. Reopening a book never starts inference.

Q&A is kept only for the current book session. Use **Copy answer** to keep it elsewhere. **Save** in the Summary pane still saves the book's extracted text and TLDR; it does not save questions or answers. Switching Summary/Ask, visiting Library or closing the expanded Reader preserves the current TLDR and question draft without cancelling work. The radio prints a short answer receipt; Expand opens the full answer. Persistent conversations, cross-book questions and Q&A saving are outside this increment.

## Development and acceptance

[Question-stage status](QUESTIONS-STATUS.md) records the earlier implementation, review and test evidence. Questions now share the integrated Reader in `dist/receipt-preview/Catecho.app`; [receipt-stage status](RECEIPT-STATUS.md) records current integration acceptance. No additional server, provider account, browser permissions or extraction dependency is required.

Synthetic acceptance uses `--reader-questions-preview` and `--render-questions <directory>` with generated algorithm examples, fake providers and in-memory stores. It must not use personal books, the normal Library, browser inbox or a live account. Agent test evidence is separate from user-operated testing.
