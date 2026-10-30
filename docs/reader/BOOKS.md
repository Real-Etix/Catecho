# Native book reading

Native book reading adds local PDF/EPUB import, cited chapter or book summaries, and explicit saving. Books now share the radio receipt and expanded Reader with ordinary readings, questions, translation and Library. See [the receipt guide](RECEIPT.md) and [current build verification](RECEIPT-STATUS.md); [BOOKS-STATUS.md](BOOKS-STATUS.md) retains the earlier book-stage evidence.

![Synthetic Book Reader result](../images/reader-book-result.png)

The Book destination includes a **Summary / Ask** switch for questions about this book's extracted text. See [Ask about a book](QUESTIONS.md) for cited answers, scope, usage and session-only storage.

## Read a book

1. Choose **Reader → Source → PDF / EPUB book…** on the radio and select a local PDF or EPUB. This first step extracts text on this Mac; it does not call Codex or save a record.
2. Check the title, chapter/page choices and readable-text coverage. Select the output language.
3. Choose a chapter or PDF page range for **Summarize selection**, or choose **Summarize book**. Review the estimated AI request count before starting. Long books require multiple requests and can take longer than an article.
4. Read the overview and section summaries. Source references show the original extracted text with PDF page numbers or EPUB locations. A whole-book overview is synthesized from section notes.
5. Use **Save** to keep a completed result or useful partial work. Find it again through **Library → Books**. Reopening uses stored text and summaries without another AI request.

Cancel stops work. During the same open session, Retry can reuse compatible completed sections. Changing the book, selected scope or output language starts a different job. A saved partial result remains readable after restart, but it does not promise to resume the old job across launches.

## Coverage and limits

The initial version handles text-bearing PDFs and unencrypted EPUB 2/3. A PDF without usable chapter bookmarks uses 20-page sections. References retain physical page numbers and differing printed page labels when available. EPUB references are chapter/section locations; they are not invented page numbers.

Pages with no extractable text are listed as missing coverage. A summary of all extracted text can still be incomplete when a book contains scanned pages, diagrams or image-based equations. OCR, visual diagrams, reliable formula reconstruction, DRM removal and password entry are not part of this stage. Extracted code keeps available indentation, but generated explanations are not executable tests or verified proofs.

EPUB extraction follows the declared reading order. Unsupported conditional CSS or markup returns an explicit error rather than silently dropping text. ZIP64/multipart archives and encrypted reading documents are unsupported.

Input is bounded to 64 MiB, with at most 2,000 PDF pages or 5,000 EPUB archive entries and 8 MiB extracted text. Archive expansion and individual entries have separate limits. An explicit job is limited to 256 AI requests; an oversized job asks for a narrower chapter/page selection instead of quietly dropping text. Each request retains the existing source-size boundary. Codex inference uses your signed-in backend and its usage allowance; local extraction/storage do not make inference offline.

## Save and privacy

Saved books use `~/Library/Application Support/CatechoReader/Books`, separate from existing saved readings. This store retains extracted text, source references, scope, coverage, language and summaries. It does not copy the original PDF/EPUB or store its absolute local path. Transient extraction files are cleaned after the job.

The book library is limited to 20 records and 256 MiB total, with a 16 MiB record limit. Saving is manual. Identical saves retain one record and the original date; changed summaries, scope or language can be distinct records. Removing a book requires confirmation and removes its saved text/results, not the original file. There is no automatic eviction or in-app trash. Private file permissions do not provide independent encryption or backups.

## Reuse and development

Extraction uses macOS PDFKit and MIT-licensed ZIPFoundation 0.9.20, with original Catecho source mapping, summary coordination and interface code. The exact upstream commit and unchanged source hashes are recorded in [ZIPFoundation provenance](../../Vendor/ZIPFoundation/UPSTREAM.md). This stage does not embed Open Notebook or start its server. It reuses Catecho's restricted Codex execution boundary rather than adding an API-key provider.

Synthetic tests and previews must never use personal books, production saved items or real captures. The historical book build is `dist/books-preview/Catecho.app`; the integrated 0.14 build is `dist/receipt-preview/Catecho.app`. Preserve the active app while running isolated fixtures. The status record distinguishes fixture tests, native UI checks, live synthetic Codex checks and user acceptance.
