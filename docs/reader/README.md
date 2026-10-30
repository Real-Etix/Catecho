# Context Reader

Context Reader adds explicit reading actions to Catecho's native Mac interface. It summarizes captured text through the installed Codex CLI and keeps numbered source passages beside the result.

The 0.14 integration adds a short receipt to the radio and a shared resizable Reader. See [using the receipt](RECEIPT.md) and [receipt-stage verification](RECEIPT-STATUS.md). The earlier standalone screenshot below documents the captured-text/source format.

![Synthetic Context Reader result](../images/reader-result.png)

## Try this build

1. Run `./build.sh` from the repository root. The output is `dist/Catecho.app`.
2. Quit any already-running Catecho copy, then open this build. It uses Catecho's existing bundle identity and preferences. Development does not replace the app in Applications.
3. Switch the radio from **Feed** to **Reader**, or open **Context Reader…** from the menu-bar menu. Readings, books, translation and Library share one expanded window.
4. Copy a short passage and choose **Source → Clipboard summary**. This is the easiest first check because it needs no Accessibility or screen-capture permission.

The Codex CLI must already be installed and signed in. The app checks `~/.local/bin/codex`, `/opt/homebrew/bin/codex`, `/usr/local/bin/codex` and the standard Codex application resource path. Run `codex login` in Terminal if the CLI needs sign-in, then reopen Catecho. This adapter uses saved CLI authentication; it does not import user model/provider configuration or API-key environment mode. CLI flags are verified against version 0.153.0; an older incompatible CLI reports an error.

## Reading actions

| Action | Result |
| --- | --- |
| **Selection** / **Command–Option–R** | Reads selected text from the last external application when it exposes an Accessibility selection |
| **Clipboard** | Reads copied text only at your click; no clipboard monitoring |
| **Screen Area** | Lets you select a rectangle, then recognizes its text locally; Escape cancels |
| **Video link** | Prepares captions or local speech transcription from accessible YouTube/Bilibili links, then summarizes; see [media setup](MEDIA.md) |
| **Audio/video file** | Transcribes an explicitly chosen local file, then summarizes with timestamps |
| **Book…** | Imports a local PDF/EPUB for coverage inspection, then explicit chapter/page or whole-book summarization; see [book reading](BOOKS.md) |
| **Book → Ask** | Answers an explicit question about the selected extracted book text, with original citations; see [book questions](QUESTIONS.md) |
| **Browser companion** | Sends selected or rendered page text to the same panel; see [browser setup](../../BrowserExtension/README.md) |

Accessibility permission is requested when you use Selection. Screen capture permission is requested when you use Screen Area. If an application does not expose its selection, copy the passage and choose Clipboard. Permission flows and app compatibility vary; the actual user-operated capture flows have not been exercised by automated development tests.

Reader controls currently use English labels. Choose **Source language**, **English**, **简体中文** or **繁體中文** in the Output control. For ordinary captured excerpts, changing the output language reruns the current capture and consumes another Codex request. In the Book pane, changing language or scope only updates preflight; choose Summarize or Ask explicitly. Cancel stops the active request. Retry uses the same captured text. Copy summary copies the TLDR and cited points; source passages remain in the panel for checking.

The panel preserves your current item. A new browser request reveals a **Next capture** count; it does not replace a result you have not finished reading. Hide the panel with Escape or its close control. Quit Catecho to stop the background reader and active inference. The app waits for capture and inference cleanup before exiting.

Choose **Save** after a summary finishes to keep it on this Mac. **Library** searches saved text and summaries and reopens a result without another Codex request. Saving is manual; unsaved results remain in memory. See [saved readings](LIBRARY.md) for storage, removal and limits.

Book questions are session-only. Existing Save retains the book and its summary, not Q&A; use **Copy answer** to keep an answer elsewhere. Each question stands alone and uses the selected original passages, with a request estimate before Ask. [Question scope, cancellation and limits](QUESTIONS.md).

## Scope and data handling

- Labels distinguish selection, clipboard, screen, page and transcript captures. A page capture is the rendered text that the extractor could obtain, not a guarantee of the entire publication.
- Screen OCR can miss formulas and layout; images/diagrams are not uploaded. Media reading covers captions or speech, not visual frames. Book reading extracts available PDF/EPUB text and reports missing locations; see [book limits](BOOKS.md) and [media scope and setup](MEDIA.md).
- Ordinary captured excerpts above 80,000 UTF-8 bytes is rejected with a smaller-excerpt suggestion. No silent truncation or paywall bypass is attempted.
- Captured text is sent to Codex for inference. Running Catecho locally does not make Codex inference offline. Your CLI account's usage limits apply.
- The Codex backend runs in a temporary directory with a read-only Codex sandbox; shell, browser, computer, apps, plugins, hooks, multi-agent and image tools are disabled and web search is disabled. Source content is treated as data.
- Temporary input/output files are removed after processing. Summaries remain in memory unless you explicitly choose Save in a library-enabled build; saved source text and results persist locally until removed. Pending browser captures exist locally until consumed or discarded; see browser setup for their location.
- Valid source IDs confirm that references point to captured passages. They do not prove that every generated claim is correct.

## Verification and developer handoff

Start with [AGENTS.md](../../AGENTS.md) and [STATUS.md](STATUS.md). The source contract and decisions are in the [design](../superpowers/specs/2026-10-26-context-reader.md).

```sh
./test-reader.sh
./test-reader-library.sh
./test-reader-library-model.sh
./test-reader-books-extraction.sh
./test-reader-books-summary.sh
./test-reader-books-store.sh
./test-reader-books-model.sh
./test-reader-book-questions.sh
./test-reader-book-question-model.sh
./test-reader-native.sh
./test-reader-shutdown.sh
./test-reader-inbox.sh
./test-reader-ocr.sh
python3 -B Tests/BrowserPackage/main.py
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s BrowserExtension/tests -p 'test_*.py'
node --test BrowserExtension/tests/*.test.mjs
python3 BrowserExtension/tests/run_dom_tests.py
./test.sh
./build.sh
dist/Catecho.app/Contents/MacOS/LittleRadio --render-reader /tmp/catecho-reader-previews
dist/Catecho.app/Contents/MacOS/LittleRadio --render-books /tmp/catecho-book-previews
dist/Catecho.app/Contents/MacOS/LittleRadio --render-questions /tmp/catecho-question-previews
```

The shutdown test runs synthetic capture, OCR and Codex subprocesses and checks their cleanup after the parent exits; process inspection needs normal macOS access. The OCR test creates synthetic English/Chinese and blank images and runs local Vision recognition, including the internal helper path. It needs ordinary macOS access when a development sandbox blocks Vision. It never captures the screen. The DOM runner uses a temporary Chrome profile and synthetic page.

The render command uses only synthetic states; it never opens the capture controller, reads a real screen/clipboard, consumes queued browser input or calls Codex. It requires ordinary macOS desktop access for AppKit rendering.

Before treating the feature as installed and ready for daily use, manually verify a copied passage, a selection in your preferred app, a screen rectangle with known text, cancellation and Quit during reading, a Chrome page after extension registration, and both English and Chinese output. [STATUS.md](STATUS.md) separates those acceptance checks from automated evidence.

Book-stage acceptance, the separate preview archive and known test-environment limitations are recorded in [BOOKS-STATUS.md](BOOKS-STATUS.md). The isolated `--reader-books-preview` mode admits only its six generated fixtures, uses an in-memory library and a fake provider, and never opens normal account/inbox/storage integrations.
