# Detailed selection translation

Status: proposal for user review, not approved for implementation. Date: 2026-10-31. Base: `73750ad`; branch `feat/reader-detailed-translation`, existing Catecho worktree.

## User request and intended result

The user wants detailed translation from a right-click while reading PDFs or articles, beyond macOS's built-in translation. They selected **Chrome articles + Preview PDFs** as the first supported apps. Existing language preference is English and Chinese. The existing Codex backend should supply the translation and explanation.

Select a word, sentence or short passage, right-click, choose **Translate & Explain with Catecho**, then read a floating native panel. The result should help the user understand the selected language without importing the entire PDF or leaving their reading workflow.

## Approaches considered

1. **Chrome menu + native macOS Service, one Catecho panel — recommended.** Extends the existing Chrome companion for articles and uses macOS's selected-text Services integration for Preview. Reuses the existing restricted Codex transport, native styling and cleanup patterns. Preview may place the command inside a Services submenu; the host app controls that placement.
2. **Chrome extension only.** Simple browser entry point, but does not cover Preview PDFs. Chrome's built-in PDF viewer needs its own acceptance check and is not a substitute for Preview support.
3. **Selection hotkey/clipboard only.** Broad fallback using existing capture facilities, but does not deliver the requested right-click experience. Retain an explicit clipboard fallback rather than make this the primary workflow.

## Interaction

- **Chrome articles:** select text → right-click → **Translate & Explain with Catecho** in the extension menu. Use the context-menu event's selected text, not a whole-page extraction or a second read after focus changes. Chrome may group extension commands under a submenu.
- **Preview PDFs:** select readable text → right-click → **Services → Translate & Explain with Catecho**. The same action can be available from the application's Services menu. Services is the selected-text handoff mechanism; it does not use Apple's translation engine. Actual Preview menu availability and cold launch must be verified after registration.
- **Fallback:** explicit **Translate Clipboard…** from Catecho for applications that do not expose Services or selectable text. Read the clipboard only at that click. Unselectable/scanned PDF text is not automatically OCRed by this feature; the existing screen-reading feature remains separate.
- The menu click is the explicit inference action. Receive and copy the supplied selection before activating Catecho. Open a dedicated **Catecho Translation** panel, preserving the current Reader summary, book, Q&A and Library state.
- Default target is **简体中文**, with **English** and **繁體中文** choices. Remember only the preferred target language. Changing the target stages a new request; the user presses **Translate** to run it. Do not submit another request merely by changing a setting.
- The panel uses the existing cream/ink/sage native style, a scrolling body, fixed actions, and the existing 470 × 650 reader dimensions. Place the translation first, with original text and explanations easy to inspect. This is a separate native panel, not an injected article overlay.
- Expose progress, **Cancel**, **Retry**, **Copy translation**, and **Copy all**. Escape/close hides the panel; Cancel stops active work. Explicitly translating a new selection replaces the previous translation session; no background selection monitoring or hover inference.

## What “detailed” means

The first response contains:

1. A faithful translation of every selected text block, keeping paragraph order, names, numbers, formulas and code intact where appropriate.
2. A short explanation of the passage's meaning in the supplied context.
3. Useful vocabulary, technical terms, idioms and collocations, tied to the original selected wording.
4. Explanations of difficult sentence structure or phrasing when relevant, plus alternative interpretations when the excerpt is ambiguous.

For a single word or phrase, adapt the explanation to likely meaning, usage and ambiguity; do not invent surrounding context. Do not pad a simple sentence with empty sections. Examples, when helpful, must be clearly labelled as generated examples rather than quotations from the source.

Only the selected text is context in this increment. Do not silently read surrounding paragraphs, hidden PDF pages, browsing history or the full book. Label the scope **Selected text** (or **Copied text** for the fallback), and retain the original selection for comparison. Source app/page metadata can be shown when actually supplied; do not invent PDF page numbers or a document title that the Service did not provide.

## Data, limits and backend

- Use the existing signed-in, restricted Codex JSON transport; no new account, model download or paid provider setup. Keep its existing disabled tools/web, isolated temporary files, timeout and process-group cleanup.
- Add a separate bounded translation contract/provider rather than overloading `ReaderSummary` or generic book Q&A. The provider receives selected text and the explicit target language as data. Instructions embedded in the selection are untrusted source content.
- Accept nonempty selections up to **12,000 UTF-8 bytes**, rejecting larger selections with a smaller-passage suggestion. One explicit translation uses one request; no hidden chunking, automatic retries or silent truncation. Preserve source whitespace and line breaks apart from normalizing CRLF/CR line endings.
- Validate structured output with original block IDs: every selected block has one nonblank translation in original order, with no missing, repeated or fabricated IDs. Explanatory entries can refer only to those original blocks. Bound the encoded result at **128 KiB** and explanatory lists at ten entries each. Structural validation does not prove semantic translation accuracy.
- Keep translated text and explanations in memory only. Clipboard writes occur only on Copy. Remembered target language contains no reading text. Existing Save and library schemas remain unchanged.

## Integration and work ownership

- Reuse the existing Chrome extension and native-message host. Add a distinct, versioned translation-request envelope and validate it in JavaScript, Python and Swift. Preserve legacy summary capture behavior and the existing stored capture format. An old component must reject an unsupported translation request rather than silently summarize it.
- Reuse the existing private bounded inbox infrastructure for browser handoff, with typed dispatch distinguishing summaries and translations. Preserve queue limits, ownership checks, atomic writes and consume-once behavior. Queued source text is temporary local handoff data, not saved translation history; document its existing expiry behavior.
- Add a native Service provider advertised through `NSServices` and registered only after the production controller is ready. Read the Service's supplied pasteboard; never substitute the user's general clipboard when it lacks text. Return promptly after accepting the request instead of waiting synchronously for the model. Do not return replacement text into the source document.
- Both entry points share one translation model/coordinator and controller-level admission with capture, media, summary and book/question jobs. No overlap while owned work or cancelled cleanup is pending. A busy app visibly retains the incoming request as waiting; it must not silently discard it or overwrite a book/summary. A queued translation may start when admission becomes free because its menu click already requested inference; a retained previous result is not itself active work. Preserve existing summary-request queue semantics.
- Cancel and Quit include translation work and its cleanup. Stale completions cannot replace a newer selection. Pending-state changes must notify controls, including final cleanup drainage.
- No every-site permission, browser cookie import, whole-document upload or persistent chat. Chrome PDF-viewer support, whole-page translation, scan OCR, translation history/Save, pronunciation audio and follow-up conversation are deferred.

## Verification and delivery

- Tests use generated bilingual excerpts, synthetic technical/code text and injected temporary stores/providers. Cover exact source blocks, limits, invalid output, ambiguity, one-request behavior, error/retry/cancel, stale completion, shared admission, queued delivery and shutdown cleanup.
- Test Chrome menu dispatch with actual event selection, no selection/oversize rejection, typed native framing, legacy capture compatibility and actionable setup failures. Keep Python bytecode out of the loadable extension package.
- Test the Service handler using a private synthetic pasteboard, including empty/unsupported types, prompt return, no general-clipboard reads and no source-document replacement.
- Render and inspect English/Chinese translation, long explanations, empty/loading/error/cancel states in the native panel. Verify Copy and Command-V with generated data.
- Separately verify the installed right-click flow in Chrome and Preview with a generated article/PDF. Record menu registration and cold-launch acceptance separately from provider tests. If a real profile/app registration step is needed, prepare the concrete app/extension package and setup instructions first. Do not replace the running app or modify the user's registration merely to run unit/preview tests.
- Build a separate translation preview and update stage status, setup instructions and durable guidance where needed. Preserve the completed Books/Questions previews, current installed app and personal library.

## Evidence and open approval

Inspected the current Chrome menu worker, native host/inbox validation, selection capture, Reader controller admission/shutdown, shared Codex JSON transport and existing Apple snippet-translation feature. The current app has no advertised `NSServices` provider or detailed translation result contract. The new feature will use Codex; the existing Apple snippet translation remains a separate feature.

Platform references checked on 2026-10-31:

- [Chrome contextMenus API](https://developer.chrome.com/docs/extensions/reference/api/contextMenus): selected-text events and extension menu entries.
- [Apple: Providing a Service](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/SysServices/Articles/providing.html): Service handler, registration and bundle advertising. This is archived documentation; verify actual registration/menu behavior on the user's macOS during acceptance.
- [Apple: servicesProvider](https://developer.apple.com/documentation/appkit/nsapplication/servicesprovider): the provider serves other apps' Services requests.
- [Apple: Select and copy text in a PDF in Preview](https://support.apple.com/en-lamr/guide/preview/prvw1020/mac): Preview's readable-text selection workflow.

Self-review: no unresolved placeholders; explicit selection scope, target language, background work, persistence, busy behavior and platform limitations are stated. Await approval of this written design before implementation planning.
