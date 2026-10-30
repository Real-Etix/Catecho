# Detailed translation stage status

Updated: 2026-10-31. Base: `73750ad`. Branch: `feat/reader-detailed-translation`; existing isolated worktree.

The user requested detailed right-click translation while reading PDFs/articles and selected **Chrome articles + Preview PDFs**. Proposed: a Chrome selection command plus a native macOS Service, opening one Codex-powered Catecho translation/explanation panel.

## Resume here

The user approved the [design](../superpowers/specs/2026-10-31-reader-detailed-translation-design.md) and implementation on 2026-10-31. Execute the first unfinished task in the [implementation plan](../superpowers/plans/2026-10-31-reader-detailed-translation.md), with component and final review. Implementation and component/whole-stage review are complete. The optimized build, live backend, synthetic native acceptance and archives pass. Activate the reviewed app/host/Service only after preserving the current session; actual installed right-click acceptance remains pending below. No registration or normal app switch has occurred. Do not repeat completed Books/Questions development. Book Q&A remains delivered and ready for user testing as recorded in [QUESTIONS-STATUS.md](QUESTIONS-STATUS.md).

## Discovery checklist

- [x] Inspect current source, guidance, status and completed-stage history.
- [x] Confirm the first supported apps with the user.
- [x] Compare a combined Chrome/Service approach with browser-only and shortcut-only alternatives.
- [x] Record a bounded design, source links and self-review.
- [x] Obtain written-design approval.
- [x] Create the implementation plan after approval.
- [x] Implement and verify Tasks 1–4 within the approved local-delivery scope; installed activation is recorded separately.

Confirmed reusable pieces: Chrome `contextMenus` and native messaging; private inbox; restricted `ReaderCodex.executeJSON`; native panel styling and owned cleanup. Needed additions: translation contract/provider/session/UI, explicit typed request dispatch, and macOS Service advertising/handler. Existing Apple snippet translation does not provide this workflow.

The source implementation adds explicit detailed translation. No installed app or permission setting has changed. Actual macOS Service menu availability and installed Chrome/Preview end-to-end behavior remain separate from the automated callback and transport tests.

## Implementation ledger

Approved design and plan committed at `a285da1`. Existing linked worktree reused; no dependency installation required. Baseline inbox suite passes three groups; Chrome worker tests pass four cases.

| Task | State | Evidence |
| --- | --- | --- |
| 1. Translation contracts/provider | Complete at `a01bcdd`, `9a15f69`, `07ed336` | Reviews approved; focused regression green; actual English→Chinese and Chinese→English translations pass |
| 2. Chrome/inbox routing | Complete at `9463303` | Spec compliant / Quality Approved; inbox5, Node89, Python30 and package checks pass |
| 3. Native Service/panel | Complete at `e33af77` + `017da38`; re-review approved | Final model5, inbox6 and owned-shutdown2 groups pass; question7, books11, library7 and native4 covering checks pass |
| 4. Root acceptance/review/delivery | Complete; whole-stage review approved at `48ad593` | Live bilingual smoke, optimized build, signature, 39 renders, visible synthetic controls and archives pass; activation remains separate |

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

## Activation boundary

No updated normal app, macOS Service or Chrome native host has been activated yet. Actual Preview/Chrome right-click-to-result acceptance is therefore **not yet verified**. The existing Chrome registration uses extension ID `pmnhcmfkinppcppipjhkholjoihojhhp` and the source BrowserExtension directory; updating that existing entry can preserve its optional video-site permissions. The clean browser-only package is also delivered for a fresh setup. Do not claim a fixture callback proves macOS menu discovery.

Activation requires closing the current Catecho session, opening the reviewed translation build, registering its Services advertisement, updating the native host to that app path and reloading the existing extension. Closing the old app discards unsaved in-memory results, so preserve those before switching. No Applications replacement, push or merge is part of this delivery.

## Local delivery artifacts

- App: `dist/translation-preview/Catecho.app` (0.13.0/build30).
- App archive: [Catecho-Detailed-Translation.zip](../../../Catecho-Detailed-Translation.zip), SHA-256 `3ccd50d51271c23f2282241442c86ad6769a6934b9333fc91e7663f53d8635ec`.
- Browser-only folder: `dist/ReadWithCatecho-Translation` (0.3.0).
- Companion archive: [ReadWithCatecho-Translation.zip](../../../ReadWithCatecho-Translation.zip), SHA-256 `12f9d2472ba9c5737a65abdaeb07091cf7dcce67e8a84630308d735fdc24cda2`.
- [User guide](TRANSLATION.md); [synthetic panel image](../images/reader-translation-result.png).

Both ZIPs pass integrity and complete runtime-file byte comparison (app20 files, companion10 files); executable mode is preserved. Archives contain only runtime files, without AppleDouble metadata or Python caches. Branch/worktree are retained; no push, merge or Applications replacement.

## Whole-stage verdict

The complete `73750ad..48ad593` change was independently reviewed against the approved design and plan. Verdict: **Approved for local handoff**, with no Critical, Important or Minor findings. Real Chrome/Preview menu discovery, Services cold launch and selected-text-to-result acceptance remain explicitly unverified until activation; callback, transport and backend checks do not substitute for those checks. The review did not repeat passed suites or modify the source.
