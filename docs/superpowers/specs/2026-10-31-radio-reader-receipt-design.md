# Catecho radio, receipt and expanded reader

Date: 2026-10-31 · Base: `0998a1d` · Branch: `feat/radio-reader-receipt`

Status: proposed design, awaiting user review. The user selected a short attached receipt with an expanded reading view and requested an interactive mockup. On review, they asked for the paper to look more like a real receipt; the revised mockup below addresses that direction. This is not approval of the remaining design or its implementation.

## Purpose and visual direction

Bring Catecho's reading tools into its radio design. The radio chooses the source and shows progress; a paper receipt emerges from its bottom with the takeaway; Expand opens one shared reading window for the complete result. Users can get a quick answer without managing separate Reader, Books and Translation windows.

Keep the incumbent cream plastic, sage display, dark ink, speaker grille, mechanical controls and Classic/Flat variants. Following the user's request for a more realistic receipt, use a narrow strip of warm thermal paper, subtle grain and edge shading, a shadow at the printer slot, a lightly curled lower edge and an irregular serrated tear. The printed side uses a centered Catecho masthead, compact source metadata, dashed rules and readable thermal-printer-style monospace text. Chinese uses a legible system fallback. The expanded reading view retains its ordinary reading typography. Avoid invented prices, order numbers or decorative QR codes.

The existing radio source and committed synthetic renders are visual authority. The companion mockup is a layout and interaction proposal using generated content, not production code or evidence that native window behavior is implemented.

Review artifacts: [standalone interactive mockup](../../reader/prototypes/radio-reader-receipt.html), [layout image](../../images/reader-radio-receipt-concept.jpg) and [receipt detail](../../images/reader-radio-receipt-detail.jpg). The live local browser companion serves this design during review.

## Alternatives and decision

| Approach | Benefit | Cost / decision |
| --- | --- | --- |
| Short attached receipt + expanded reader | Quick desktop glance, sufficient width for books and explanations | Two coordinated surfaces; recommended and selected by the user |
| Everything in a scrolling attached receipt | One continuous paper surface | Narrow code, lengthy translations and screen-height limits; not selected |
| Freely detachable receipts | Multiple items can remain visible | Additional window/history management; not selected |

## Radio and entry points

Add a clear Feed / Reader mode switch inside the display. Feed keeps its existing channel, story navigation, settings, usage accounting and edge behavior. Channel/previous/next controls continue to mean feed navigation; they are disabled while Reader is visible, rather than assigned unrelated meanings. Switching modes preserves both modes' current state.

Reader shows the current source title, actual capture scope, output target, progress/error and one contextual primary action. Keep the display quiet: use a Source menu and Library entry instead of placing all capture buttons on its face. The title wraps or truncates without covering controls; the complete title remains available in the expanded view and accessibility label.

Source entries use existing capabilities:

- Selected text, clipboard summary and screen-area OCR.
- Video link, with a paste-friendly native field for YouTube/Bilibili links and the existing browser-assisted path.
- Local audio/video for speech transcription.
- PDF/EPUB book import, opening scope controls before summarization.
- Translate clipboard, opening its existing explicit translation flow.

Chrome's Read/Translate context menus, Preview's translation Service and existing shortcuts route to the same presentation. Chrome page capture remains through the companion; the radio does not imply it can read the current Chrome page without that action. Capture selected text before focusing Catecho. Source selection and processing retain the current explicit-action contract; hover, mode switches and opening Library never capture or infer.

The source-specific primary action is Read/Summarize, Translate, Choose scope, Cancel or Retry. When an existing result is present, generating again is explicit. A target-language change stages a request: the displayed result continues to show its actual language until a new result succeeds. Support current source-language, English, Simplified Chinese and Traditional Chinese output options where the backend already supports them.

## Attached receipt

Center a paper slot near the bottom edge of the radio, below the existing hardware controls. The paper is narrower than the shell: approximately 286 points against the current 350-point shell. Keep the existing radio body dimensions; its containing window gains the receipt area.

The sheet must visibly emerge from the middle of the opening. Center it horizontally with equal dark margins on both sides, and anchor its top at the aperture's vertical midpoint. Draw the dark cavity behind the paper so the paper visibly occupies the lower half of the hole. Use a separate, narrow contact lip above the sheet at that midpoint; do not draw the whole opaque black slot in front of the paper. Draw the lower shell behind the exposed sheet. No strip of plastic may separate the opening from the paper. Use the same centerline geometry for the sheet origin and animation clipping; the moving sheet must never paint over the controls above the opening. Source menus stay above the printer layers.

Keep that connection sharp: a solid slot edge with a narrow contact line and clearly defined paper sides. Do not apply a blurred inset shadow to the top of the sheet or a drop-shadow filter to the combined radio/paper surface. Paper texture and the lower curl remain subtle; any shell depth is drawn behind the paper rather than diffused across the opening.

A receipt contains a printed masthead, result kind, actual result language, a brief result preview and source/scope or coverage information. Put Copy / Save / Expand in a small, always-accessible action row below the torn paper edge, visually separate from the print. Source references on paper remain clickable. Printed text uses dark ink with strong contrast; texture must not obscure characters. Result kinds remain distinct:

| Workflow | Receipt | Expanded view | Save behavior |
| --- | --- | --- | --- |
| Selection, article, clipboard, OCR | Existing TLDR, visually bounded preview | Full TLDR, key points, original captured passages | Existing explicit local Save |
| Video / audio | Transcript-based TLDR | Full result, transcript provenance and source references | Existing explicit local Save |
| PDF / EPUB summary | Existing summary with chapter/page coverage | Scope controls, complete or partial summary, citations, extracted source text | Existing explicit book Save |
| Book question | Short answer preview, labelled Book answer | Full answer, question, evidence and original citations | Session-only Copy |
| Detailed translation | Translation preview, labelled Translation | Full ordered translation, meaning, terms, structure, ambiguity, examples and original blocks | Session-only Copy translation / Copy all |

The receipt uses existing validated output; it never makes an extra AI call to produce a shorter version. Visual truncation is marked as a preview and never changes the full text, Copy payload or saved content. Do not label a translation or book answer as TLDR. Keep the critical scope/partial-result label visible even when the body is shortened.

Summary Copy retains the existing full summary copy contract. Translation and Q&A Copy retain their own contracts. Save feedback is consistent between paper and expanded view. No physical printing, receipt image export, detachable paper or new receipt-history database in this stage.

## Expanded reader and Library

Use one resizable reading window with a shared paper background, header, typography, source context, action footer and citation treatment. Reuse the current Reader/Book/Translation models and their content components. This window replaces their separate presentation paths while their typed requests, results and persistence rules remain distinct.

Initial size is approximately 620 × 690 points, clamped to the available desktop; a smaller supported size keeps a scrollable content area and visible controls. Place it beside the radio when there is room, otherwise within the current screen's visible frame. Never widen or shrink the radio to imitate a document viewer. The mockup displays both surfaces together for comparison; production opens the expanded view only through Expand or an action requiring its controls.

- Ordinary summaries: full TLDR, all key points and expandable original passages. A citation opens the relevant source block, not merely the top of the source list.
- Books: import/metadata, PDF physical-page range or EPUB chapter/whole-book scope, estimates, Summary / Ask tabs, complete or partial results and existing Cancel/Retry controls. Scope edits do not relabel an older result; its actual covered range remains explicit.
- Translation: full translation first, then language explanations and original blocks. Pending target changes remain visibly separate from the result's language. Include waiting and Clear waiting behavior.
- Library: one entry point with Readings / Books, existing search, Open and confirmed Remove. Opening saved content uses existing validated local data without inference. Q&A and translation are not added to saved categories.

Opening Library, navigating a view or collapsing the reading window does not implicitly cancel a job or discard an in-session result. An explicit replacing action still follows the existing controller admission rules. Keep the current book scope, question draft and relevant view position when moving between compact and expanded presentations; do not recreate all models on each window reveal.

## Progress, errors and queues

The radio and expanded view observe the same operation state. Show real extraction/transcription/inference stages and meaningful book request estimates; do not invent completion percentages. Cancel, Retry and waiting captures remain reachable.

Keep a stable snapshot of the last displayed receipt while a new request is running or fails. Identify it as the previous result when needed. Replace its content, actual language, source identity and citations together only when the new result is ready for presentation. A partial book result can be presented only with its explicit incomplete coverage. Never attach old text to a new source title or language.

Incoming Chrome/Service actions retain their existing typed admission and queue behavior. Waiting work must not replace an active result or steal its controls. Distinguish current operation, waiting summary captures and waiting translations. The shared window does not merge queues or make Clear waiting consume another lane.

Errors name the failing source stage and offer existing recovery actions. No captions, inaccessible media and unreadable book pages remain honest limitations; paper styling does not imply that unavailable material was read.

## Motion, placement and input

- On a newly ready result, feed the paper steadily over approximately 1.8 seconds, following the user's request for a slower movement. Use constant speed instead of an initial ease-out burst. The sheet moves down from inside the slot through a clip at the aperture; only the exposed portion is visible. Expand makes the full result available immediately during the motion. Content does not type out character by character. No sound, extra processing delay or extra provider request.
- Reduce Motion presents the result immediately. Reopening Library, expanding/collapsing or revealing an existing receipt does not replay the printing animation.
- Size the combined radio and paper against `NSScreen.visibleFrame`. Preserve the original edge anchor; clamp the presentation frame without overwriting the stored anchor just because paper appeared.
- Normal paper height is content-dependent, capped around 320 points including the printed masthead and footer; reserve about 40 additional points for the external action row. The body preview shows at most about five printed lines. Calculate available paper height after reserving the action row. If the paper does not fit, reduce the preview body while retaining result kind/scope, status and Expand. With under approximately 170 points available for paper, use a compact result strip rather than tiny text. If even the strip and actions cannot fit, keep an Open result control on the display. No controls or paper may extend behind the Dock or menu bar.
- Tucking hides radio and receipt together, retaining their session state. Settings use the existing flip behavior; temporarily hide attached paper while the back is shown, and restore it without another print animation.
- Escape dismisses the foremost menu/dialog first, then collapses the expanded reader, then follows existing radio tuck behavior. Cmd-V/A/C, tab order, visible focus and existing Save/Library/selection shortcuts remain appropriate to the focused surface. Controls have VoiceOver labels and status updates are announced without repeatedly reading the entire receipt.
- Use the existing English/Chinese UI language mechanism for the new shared controls. Keep actual result language separate from UI language. Preserve code whitespace and readable Chinese text. Use the thermal monospace treatment only on the short receipt; retain ordinary reading fonts for prose in the expanded view.

## Implementation boundaries

This is a native SwiftUI/AppKit presentation change. The approved native books and existing Codex backend stay in place. Do not introduce a webview runtime, fork an unrelated reader application, rewrite media extraction, change library formats or start new subscription integrations.

Proposed responsibilities, to refine into a written implementation plan after approval:

1. **Presentation state and receipt adapter:** a main-actor coordinator tracks mode, active result identity and visible destination. A read-only adapter creates receipt previews from typed existing results, preserving source, language, completeness and available actions. Existing models remain authoritative for operations and data.
2. **Radio integration and placement:** a small Reader display component, paper surface and deterministic combined-frame calculation. Integrate with `RadioView`, `RadioPlacement` and `DesktopController` without changing feed semantics.
3. **Shared reader shell:** unify navigation/header/footer and embed the existing content components. Keep source-specific controls in focused files; do not turn `RadioView` into a complete books/translation implementation.
4. **Entry-point routing:** let `ReaderController` present destinations through the coordinator while retaining capture, typed inbox ownership, cancellation, retired work and graceful shutdown.

The current root guide says to keep the translation's “transient panel separate.” After this design is approved, update that durable rule to require separate typed translation state and transient persistence within the shared presentation. Do not weaken the underlying inbox, validation or Save rules. Design decisions belong here; execution tasks belong in a plan; acceptance evidence belongs in stage status.

## Verification and acceptance

Use generated fixtures and isolated preferences/stores. Before implementation claims are made, verify:

- Every existing source path reaches the shared surface; transcript vs excerpt and chapter/page scope remain accurate.
- Receipt snapshots cannot pair one result with another source, language, book scope or citation set; partial results are labelled.
- Expand/collapse, mode changes, Library Open and settings/tuck preserve state and perform no extra inference or persistence.
- Save/Copy remain consistent with current contracts; Q&A/translation do not gain implicit persistence.
- Cancel/Retry, waiting queues, busy admission, retired cleanup and Quit still satisfy their existing regression suites.
- Frame calculations cover left/right anchors, multiple screens, small visible heights and display changes. All actions remain accessible at compact dimensions.
- Static and mid-feed renders show paper emerging at the slot's vertical midpoint, centered horizontally with equal dark margins, above the cavity and under its separate contact lip. The clip prevents the moving sheet from covering upper controls; source menus remain above it.
- Native synthetic previews cover Classic/Flat, English/Chinese, long titles/text/code, idle/loading/error/partial/result, books, Q&A, translation and Library. Verify visual output and keyboard/VoiceOver semantics, not only builds.

Deliver a reviewed native build after approval and implementation. Activating it must respect the user's current session; the running 0.13 build is not changed during design review.

## Mockup interpretation

The local visual companion demonstrates Article, Video, Book, Translate and Library, Classic/Flat materials, compact receipts and Expand. Its content and estimates are generated fixtures. Browser preview controls are not proposed application chrome. The prototype does not implement native capture, full localization, provider responses, actual persistence, window anchoring or production queue semantics; the requirements above govern those behaviors.
