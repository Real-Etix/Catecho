# Detailed translation stage status

Updated: 2026-10-31. Base: `73750ad`. Branch: `feat/reader-detailed-translation`; existing isolated worktree.

The user requested detailed right-click translation while reading PDFs/articles and selected **Chrome articles + Preview PDFs**. Implemented: a Chrome selection command plus a native macOS Service, opening one Codex-powered Catecho translation/explanation panel.

## Resume here

The user approved the [design](../superpowers/specs/2026-10-31-reader-detailed-translation-design.md), implementation, and then **Activate now** on 2026-10-31. All tasks in the [implementation plan](../superpowers/plans/2026-10-31-reader-detailed-translation.md) are complete. The reviewed 0.13.0/build30 app is running; the existing Chrome companion/host and macOS Service are active. Actual Chrome right-click translation and Preview Services translation, including cold launch, pass with generated text. Await user feedback; do not repeat completed implementation or activation. Books/Questions development remains complete; no Q&A user acceptance is inferred from this request.

## Discovery checklist

- [x] Inspect current source, guidance, status and completed-stage history.
- [x] Confirm the first supported apps with the user.
- [x] Compare a combined Chrome/Service approach with browser-only and shortcut-only alternatives.
- [x] Record a bounded design, source links and self-review.
- [x] Obtain written-design approval.
- [x] Create the implementation plan after approval.
- [x] Implement and verify Tasks 1–4 within the approved local-delivery scope; installed activation is recorded separately.

Confirmed reusable pieces: Chrome `contextMenus` and native messaging; private inbox; restricted `ReaderCodex.executeJSON`; native panel styling and owned cleanup. Added: translation contract/provider/session/UI, explicit typed request dispatch, and macOS Service advertising/handler. Existing Apple snippet translation does not provide this workflow.

The active app now supports explicit detailed translation. Existing Chrome extension identity and optional video-site permissions were preserved. The observed installed-menu checks below are separate from automated callback, transport and provider checks.

## Implementation ledger

Approved design and plan committed at `a285da1`. Existing linked worktree reused; no dependency installation required. Baseline inbox suite passes three groups; Chrome worker tests pass four cases.

| Task | State | Evidence |
| --- | --- | --- |
| 1. Translation contracts/provider | Complete at `a01bcdd`, `9a15f69`, `07ed336` | Reviews approved; focused regression green; actual English→Chinese and Chinese→English translations pass |
| 2. Chrome/inbox routing | Complete at `9463303` | Spec compliant / Quality Approved; inbox5, Node89, Python30 and package checks pass |
| 3. Native Service/panel | Complete at `e33af77`, `017da38`, `d5d5b7d`; re-review approved | Final model5, inbox6 and owned-shutdown2 groups pass; question7, books11, library7 and native4 covering checks pass |
| 4. Root acceptance/review/delivery | Complete; whole-stage and activation correction reviews approved | Live bilingual smoke, optimized build, signature, 39 renders, visible synthetic controls, archives and actual Chrome/Preview activation pass |

## Provider and regression evidence

The first real provider attempt returned `invalid_json_schema` because strict output did not permit `uniqueItems`. Removing that provider keyword retained Swift uniqueness validation. The next bounded schema timed out at 90 seconds; a one-sentence diagnostic also timed out at 180 seconds. The unchanged summary schema returned in 9.8 seconds. The same translation structure without server-side `minLength`, `minItems` and `maxItems` constraints returned in 11.4 seconds. This isolates a schema-dependent stall; it does not establish that those keywords are unsupported.

At `07ed336`, the fixed provider keeps the strict required fields/types while local Swift validation enforces all original byte, count, nonblank, quotation and block-coverage requirements. The fake CLI regression failed before the fix and passes after it; both correction reviews are approved. Transport, model selection, account handling and timeout remain unchanged.

The final real-provider smoke (session32560, exit0) made the two planned calls using generated text only. English technical prose returned complete Chinese translations for both blocks, idiom/technical-term explanations and grammatical explanations quoting the original words. Chinese prose returned complete English translation and valid source references. Structural checks passed; a direct reading also confirmed the central distinction between an invariant condition and changing variables was retained. This is backend evidence, separate from UI/menu acceptance.

The existing aggregate suite passed 318 checks before the final provider-schema correction. The later provider-schema and inbox-clear changes are covered by their focused suites, live translation smoke and final optimized build; the other recorded aggregate inputs are unchanged. No personal content was captured or transmitted for these checks.

## Native review and final build

The Task3 component review found an arbitrary 1,000-entry disk-clear limit. Correction `017da38` adds `ReaderInbox.discardPendingTranslations()`: one validated snapshot of translation filenames, unlink-only removal, continued handling after individual failures, and an actionable error if removal failed. It preserves the summary lane, active translation and distinct later arrivals. The 1,001-entry behavioral regression failed before the correction and passes after it. Three measured clears take approximately 0.13 seconds each. A concurrent 4,002-file fixture verifies that a request arriving after the snapshot survives. Re-review is **Spec Approved / Quality Approved**, with no remaining component findings.

Optimized `./build.sh dist/translation-preview` (session14285) exited0. App is **0.13.0/build30**. All 145 recorded build inputs match; strict/deep codesign verification passes; exact NSServices metadata, 17 bundled resources, 25 ZIPFoundation upstream hashes and 10 browser package assets match their sources. Companion version is **0.3.0**. The initial build was invalidated by a concurrent provider source correction and is not counted as a successful build.

All 39 native renders completed: translation6, Reader/Library12, Books12, Questions9. Translation states were inspected for hierarchy, long Chinese wrapping, code indentation, fixed footer controls and scrolling. Existing affected panels were inspected alongside them. The generated translation screenshot is a synthetic illustration, not actual model output.

Visible isolated native acceptance (session57787) passed generated translation, staged English target retaining the Chinese result until Translate, explicit translation, Copy all and Copy translation with Command-A/V into the synthetic editor, fake failure then Retry, waiting requests and automatic drainage, Cancel, Clear waiting, scrolling to originals, Escape hiding the window, and Command-Q exit0. The supplied Service pasteboard callback is covered by the native tests. Synthetic previews use injected providers/stores and never register Services or touch the normal library. The existing Books app remained running after preview exit.

## Activation and real menu acceptance

After the explicit **Activate now** reply, the old Books app quit normally. The existing native host was updated to `dist/translation-preview/Catecho.app`; both installed Python host files match source. Chrome's existing extension `pmnhcmfkinppcppipjhkholjoihojhhp`, loaded from BrowserExtension, was reloaded at0.3.0. The previously granted YouTube/Bilibili/subtitle-CDN permissions remain on. No new browser permissions or Applications replacement were required.

A generated article served only on localhost was opened in Chrome. Its selected sentence, “The result hinges on an assumption: the input is sorted,” was submitted through **Read with Catecho → Translate Explain with Catecho**. The real app returned the full Chinese translation, an explanation of “hinges on,” and the colon structure, with the selected sentence as the sole original block and the supplied page title/URL. The native host showed successful delivery; the translation inbox drained.

Initial Services registration exposed a metadata omission: the service was registered but absent from Services menus. Apple requires `NSRequiredContext` even when no additional filtering is needed ([Services Properties](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/SysServices/Articles/properties.html)). Correction `d5d5b7d` adds an empty dictionary. The generated Info.plist was refreshed directly from the corrected build template, then re-signed. All 7,530,368 Mach-O bytes preceding the code-signature payload match the prior optimized executable; no Swift code changed. The updated signature, metadata, resource and145-input checks pass. LaunchServices and the Services cache were refreshed for this exact app path.

With Catecho stopped, Preview displayed **Services → Translate & Explain with Catecho** for selected text in the generated Algorithms.pdf. Invoking it cold-launched the exact updated app (PID82612 at acceptance) and translated only the selected word “halves.” The real answer explained both its noun and verb meanings and explicitly stated that the missing sentence context prevents choosing between them. This verifies menu discovery, supplied-selection scope, callback, cold launch and real inference together. No source PDF text was replaced.

The two owned Chrome test/setup tabs and generated PDF window were closed; the localhost server was stopped. The original Chrome tab remains. The updated Catecho stays open with the translation panel ready for use. The initial Preview automation connection timed out before a document was open; opening the generated PDF directly resolved that tooling issue. No application code workaround was added for it.

## Local delivery artifacts

- App: `dist/translation-preview/Catecho.app` (0.13.0/build30).
- App archive: [Catecho-Detailed-Translation.zip](../../../Catecho-Detailed-Translation.zip), SHA-256 `03f1e3fda6f22d18f210ebaaee3bd481e1257e772a3127dcf978083631ee2bd3`.
- Browser-only folder: `dist/ReadWithCatecho-Translation` (0.3.0).
- Companion archive: [ReadWithCatecho-Translation.zip](../../../ReadWithCatecho-Translation.zip), SHA-256 `12f9d2472ba9c5737a65abdaeb07091cf7dcce67e8a84630308d735fdc24cda2`.
- [User guide](TRANSLATION.md); [synthetic panel image](../images/reader-translation-result.png).

Both ZIPs pass integrity and complete runtime-file byte comparison (app20 files, companion10 files); executable mode is preserved. Archives contain only runtime files, without AppleDouble metadata or Python caches. Branch/worktree are retained; no push, merge or Applications replacement.

## Whole-stage verdict

The complete `73750ad..48ad593` change was independently reviewed against the approved design and plan. Verdict: **Approved for local handoff**, with no Critical, Important or Minor findings. The Services-only correction `d5d5b7d` was re-reviewed and approved with no remaining findings. Actual Chrome translation and Preview Service discovery/cold launch now satisfy the activation boundary for the generated examples above. The review did not repeat passed suites or modify the source.
