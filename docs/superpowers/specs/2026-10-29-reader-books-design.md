# Catecho book reading — approved design

Date: 2026-10-29 (Asia/Shanghai). Base `1a804bf`. Status: user approved Native Catecho books on 2026-10-29; implementation follows the linked task plan.

## Goal and authorization

The user wants useful knowledge from long books, including algorithm books, in English or Chinese. They have accepted the existing text/media reader and local Save/Library workflow, and asked to continue the original plan. That plan named Open Notebook for book research but did not specify deployment or how it would use Catecho's signed-in Codex backend. This design makes that decision concrete.

## Approaches considered

| Approach | Benefit | Cost and fit |
| --- | --- | --- |
| Native Catecho book reading (recommended) | One interface, existing Codex sign-in, explicit local saving, direct page/chapter references | Catecho must add book extraction/orchestration; broader notebook chat comes later |
| Integrate a full Open Notebook server | Existing notebooks, many document formats, search and research chat | Separate database/app worker, setup and model configuration; its documented provider setup is not a drop-in use of Catecho's Codex CLI adapter |
| Use Open Notebook/content-core only as an extraction service | Reuses broad extraction support | Adds substantial runtime/provider/web dependencies while Catecho still needs its own source mapping, job lifecycle and Codex summarization |

The user approved this native approach after reviewing the alternatives. It follows the local-first choice and single Catecho interface; no Open Notebook server will be installed.

## Approved user experience

1. Choose **Book…** in Context Reader and select a local PDF or EPUB. File selection starts local inspection only; it does not automatically call AI or save the book.
2. Show title, detected chapters or PDF page ranges, readable-text coverage, and the selected output language. For a PDF without usable bookmarks, show page ranges rather than inventing chapter names.
3. Choose **Summarize selection** (chapter/page range) or **Summarize book**. Before the latter starts, show the amount of extracted text and estimated number of AI requests. Large books use multiple requests, with progress and Cancel.
4. Show a concise overall TLDR and expandable section summaries. References reveal original extracted passages with PDF page numbers or EPUB chapter/section locations. Keep code line breaks where extraction provides them.
5. **Save** retains the book's extracted text, summaries, source map, language and coverage metadata locally. Library exposes saved books alongside saved readings and reopens them without extraction or AI. Unsaved results remain transient. Removal requires confirmation.

Keep the native cream/ink/sage styling and existing reader panel. Use a book-specific pane within it, with back navigation; no separate dashboard or mandatory browser/server setup. Preserve selection, clipboard, screen, video, radio and existing library controls.

## Extraction and source coverage

Use macOS PDFKit for PDFs and MIT-licensed ZIPFoundation for bounded EPUB archive reads. Catecho owns EPUB package/spine/navigation interpretation and source attribution. Pin the reviewed upstream release/commit and record license/provenance before importing code; do not implement ZIP compression from scratch. Open Notebook remains a researched reference, not copied or integrated code in this option.

Initial formats are text-bearing PDFs and unencrypted EPUB 2/3. Read EPUB spine order, exclude scripts/styles/navigation boilerplate, and never fetch external resources or execute embedded content. Resolve archive paths safely, reject traversal, and bound decompression. PDF extraction preserves physical page numbers; display printed labels separately when available. A PDF outline may supply chapter boundaries, otherwise use explicit page sections. EPUB references use the book's internal chapter/section order, without invented page numbers.

Scanned/image-only pages are identified as unreadable in this first increment. Mixed-content extraction shows the exact excluded pages/sections. A whole-book job can summarize all extracted text but must say that it is incomplete if pages were unreadable. Never silently truncate a book or treat a table of contents as full coverage. Diagrams, images, reliably reconstructed formulas, OCR, DRM removal and password handling are outside the initial increment. Algorithm explanations remain summaries of available text, not verified proofs or code execution.

## Summarization architecture

Add a separate book document/source contract rather than raising the existing reader's 80,000-byte capture limit. It retains ordered paragraphs/blocks, section/page locators and stable source IDs. Preserve source/code whitespace in this contract; the short-excerpt normalizer must not destroy indentation in stored book passages.

An owned cancellable extraction job runs away from the main actor. An owned serial summarization coordinator divides selected text on source boundaries, obtains bounded section notes through the restricted Codex backend, and recursively combines notes into a book overview. Each intermediate reference maps back to original source IDs; final claims must cite available original passages. Validate IDs at every stage. Clearly label an overview synthesized from section summaries. Failed/cancelled jobs retain useful completed work only in the current session and label partial results; they never claim completion. Retry resumes compatible completed chunks in that session, and changing the input or language invalidates them.

Reuse the current restricted Codex execution boundary, authentication, timeout, subprocess ownership and cleanup. Add a book-specific prompt/output contract without weakening tool restrictions or altering ordinary reader behavior. No embeddings/provider account are required for this summary workflow. Source text and intermediate notes are untrusted data. Do not execute book code or follow instructions embedded in a source.

Bounds: input file 64 MiB; PDF 2,000 pages; EPUB 5,000 entries, 16 MiB per decompressed entry and 256 MiB total decompressed data; extracted book text 8 MiB. Each request remains within the existing 80,000-byte source budget, with a target of at most 48,000 bytes for book source/notes. Bound compact intermediate notes to 8,000 bytes and total work to 256 AI requests per explicit job. Preflight the job estimate; reject over-limit jobs with chapter/page selection guidance. No silent omissions to meet a limit.

## Local storage and compatibility

Use a separate schema-versioned book record/store under `~/Library/Application Support/CatechoReader/Books`, preserving existing reading-library schema and files unchanged. Initial book-store bounds: 20 records, 256 MiB aggregate, 16 MiB per record. Store extracted text and results, not the original PDF/EPUB or absolute local file path. Citations can reopen saved passages without requiring the original file.

Apply existing explicit-Save semantics, content identity including summary/language/coverage, duplicate handling, private permissions, atomic writes, bounded reads/locks, corrupt-record preservation and validated removal. Library presents readings and books through an explicit display adapter rather than treating long books as ordinary capped ReaderCapture records. If storage is full, ask the user to remove items; do not evict automatically. Saving partially completed work includes its actual coverage and partial status.

## Acceptance and delivery

Use generated synthetic English/Chinese PDFs and EPUBs with known chapter order, page boundaries, code blocks and source references. Verify extraction against those fixtures, malformed archives, blocked remote resources, limits, missing/empty/scanned pages and cancellation. Prove every selected source block is represented in the job plan, validate references through multiple reduction levels, and test partial failure, retry, changed input/language and shutdown. Use fake providers for most checks and a small synthetic live Codex smoke only if needed. Do not read personal saved records/books for automated acceptance.

Verify book Save/reopen/search/remove with temporary stores; existing reading records remain readable and unchanged. Inspect native renderings and test the visible synthetic import/scope/progress/result/library flow. Run affected regressions, compile and sign `dist/books-preview`, review the whole stage and package separately. Preserve the working `dist/library-preview` and running app until the user requests a switch. No push, merge or Applications replacement.

## Later increments

Ask questions across books, notebook conversations, semantic search, OCR/formula/layout processing, cloud/Karakeep synchronization and Open Notebook connection are separate increments. They are not prerequisites for this book-to-TLDR workflow.

## Sources checked

- [Open Notebook README and deployment/provider requirements](https://github.com/lfnovo/open-notebook): official standard setup uses database and app/worker services plus configured language/embedding providers.
- [Open Notebook adding sources](https://github.com/lfnovo/open-notebook/blob/main/docs/3-USER-GUIDE/adding-sources.md): PDF/EPUB support and scanned-PDF caveats.
- [Open Notebook processing engines](https://github.com/lfnovo/open-notebook/blob/main/docs/3-USER-GUIDE/content-processing-engines.md): simple extraction versus optional heavier Docling/OCR support.
- [Open Notebook dependencies](https://github.com/lfnovo/open-notebook/blob/main/pyproject.toml) and [content-core dependencies](https://github.com/lfnovo/content-core/blob/main/pyproject.toml): basis for the extraction-service trade-off; not evidence of a pinned dependency in Catecho.
- [PDFKit PDFDocument](https://developer.apple.com/documentation/pdfkit/pdfdocument) and [ZIPFoundation](https://github.com/weichsel/ZIPFoundation): native extraction/archive foundations. The implementation pins ZIPFoundation 0.9.20; its exact commit, license and unchanged-file hashes are recorded in the [vendored provenance](../../../Vendor/ZIPFoundation/UPSTREAM.md).
