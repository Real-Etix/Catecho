# Radio / receipt integration status

Started: 2026-10-31 · Base: `0998a1d` · Branch: `feat/radio-reader-receipt`

## Current state

The user approved the final centered, slower thermal-paper mockup and the integrated Reader design on 2026-10-31, explicitly requesting implementation. Native implementation starts at `96164b7` on the existing isolated branch. The [approved design](../superpowers/specs/2026-10-31-radio-reader-receipt-design.md) and [implementation plan](../superpowers/plans/2026-10-31-radio-reader-receipt.md) govern this stage.

The design iterations established realistic printed typography/texture/tear, controls outside paper, 1.8-second constant-speed feeding, a sharp joint, and paper emerging from the exact midpoint of the dark cavity beneath a separate contact lip. These are approved requirements, not outstanding design questions.

| Task | State |
| --- | --- |
| Immutable receipt/presentation/placement | Implemented `2f2429d`; scoped review approved, receipt/native regressions pass |
| Shared expanded Reader and routing | Implemented `4a29a20`; scoped review approved; Save-feedback isolation correction included in Task 4 |
| Radio mode/paper/window integration | Implemented `b72b384` + capture-state correction `c83007c`; re-review approved |
| Synthetic native acceptance and reviewed build | Complete through `fb28042`; whole-stage re-review approved; signed 0.14.0/build31 and verified ZIP ready |

## Discovery and preview evidence

- Inspected existing radio/materials/placement and Reader, Book, Library and Translation presentation paths.
- Reused the incumbent Classic/Flat cream, sage and ink design; generated mockup content only.
- Interactive browser mockup is local, in ignored `.superpowers/brainstorm/84086-1793380971/content/`, with a [versioned standalone copy](prototypes/radio-reader-receipt.html) and [layout image](../images/reader-radio-receipt-concept.jpg). It is a design aid, not production code or native acceptance evidence.
- Browser inspection covered article/book layouts, book-question routing, Chinese translation, staged language changes, Library search/no-match and saved-book category, Classic/Flat styling and compact paper. No application tests or native window acceptance are claimed for this design-only change.
- Spec self-review checked scope, explicit actions, typed queues, result/source identity, Save boundaries, screen fit, localization and the existing translation-panel guidance that must change only after approval.
- The short-receipt choice and final written design are now approved; implementation approval was explicit.
- The thermal-paper revision is `radio-receipt-thermal-v1.html` in the local companion, with the versioned prototype updated to match. Inspected the English article and compact Chinese translation in the browser; the printed area is distinct from its controls.
- Slot attachment revision: `radio-receipt-slot-v1.html`. Before correction, the sheet started below the opening and the casing covered a 7-pixel band below it; both browser attachment checks failed. After correction, the sheet starts at the aperture, remains visible immediately below its lip, and is clipped at the aperture during the feed animation. Layer ordering and source-menu visibility pass. Added a preview-only Replay paper feed control; it makes no AI request.
- Motion revision: `radio-receipt-motion-v2.html`. Browser inspection confirms 1.8-second linear motion, changing sheet position inside the slot clip, and no combined/paper drop-shadow filters or upper paper inset shadow. The browser preview remains separate from the running native app.
- Current companion revision: `radio-receipt-center-exit-v1.html`. Before correction, the sheet's entry was not at the aperture midpoint and the whole black bar covered it. After correction, the browser measures exact vertical midpoint alignment, zero horizontal center difference, equal 11-pixel side margins, cavity below paper and a separate 1-pixel lip at the entry. The clip is anchored to the same midpoint.

## Next action

The user requested activation after delivery. The old 0.13 process quit gracefully and the reviewed 0.14.0/build31 app is now open in Reader mode. Await user testing of the receipt and shared Reader; do not restart completed implementation stages. [Translation status](TRANSLATION-STATUS.md) records the preceding activation.


## Verified local build

The native fixture helper is `Sources/App/RadioReceiptPreview.swift`, outside Reader-only compile globs. Main dispatches only explicit `--render-receipts` / `--reader-receipt-preview` or the fixture-only plist marker. The production Desktop initializer is unchanged; an optional fixture initializer supplies generated models and bypasses integrations. The existing login-item preview guard also recognizes this fixture. Readings and Books expose Save-only feedback, so later Library search/removal errors cannot appear beside an older snapshot as its Save result.

[Usage and verification commands](RECEIPT.md#synthetic-verification) describe the 21-frame matrix, exact original-code reference expansion, native composition and interactive fixture entry points. Build target: `dist/receipt-preview/Catecho.app`, version 0.14.0/build31, original bundle/executable identity and Service declaration. The production plist must not include the fixture marker. No activation or Chrome/Service registration change is part of this candidate.

Task 4 logs and review handoff are in `.superpowers/sdd/receipt-task-4-report.md`. Passing synthetic tests does not establish live capture/permissions/provider or full accessibility acceptance. Final review and artifact evidence are recorded below.

### Focused verification

All checks below use generated input, memory stores or private temporary stores. Native checks run in a macOS desktop session. The earlier unchanged general suite has 318 passing records; it was not repeated for this fixture/feedback change.

| Check | Evidence |
| --- | --- |
| Workspace + Save feedback | 3 PASS groups; failing Library search reproduced before the fix, both categories now isolate Save feedback |
| Reading Library model | 7 PASS groups; snapshot save, failures, stale search, restore and shutdown |
| Book model/Library | 11 PASS groups; scoped feedback, removal, source/code identity and shutdown |
| Native radio regression | 8 PASS groups; once-only print, Reduce Motion, anchors, mode restoration and actual injected capture cleanup |
| Receipt fixture lifecycle | 3 PASS groups; real Desktop mount/reveal/settings/tuck/restore, no replay/inference/Services; actual Book/Translation prior-result labels and original code; generated capture cancellation must drain on Quit |
| Build/artifacts | 0.14.0/build31, 154 source/resource/toolchain hashes; strict ad-hoc signature and version/Service/resource/upstream/browser verification |

The first long-text reading fixture also confirmed the pre-existing short-excerpt normalizer collapses within-paragraph whitespace. This stage retains that authoritative format; code-preservation acceptance uses Books and Translation, whose original blocks preserve indentation. The handoff composition uses a Book receipt and its original code source. No claim of verbatim code capture is added to ordinary short-excerpt readings.


### Native citation investigation

The initial synchronous150-ms offscreen images stopped before the requested code was fully visible. Root tested both a new and retained native Reader window through the isolated GUI: Translation source2 opens the original indented code above the action row. A mounted native bitmap regression also passes when the main executor can settle. This is a premature fixture-rendering issue, not a reproduced production scroll defect. Commit `2cf1020` fixes the fixture with bounded asynchronous native layout stabilization; scoped review approved, five native groups passed, and the final matrix was refreshed. Production citation scrolling remains unchanged.

### Whole-stage review and closure

Review covers `96164b7..efe0f47`, followed by renderer correction `2cf1020` and bundled UI correction `fb28042`. Final re-review approves delivery with no Critical/Important findings. Both Important findings are closed: all paper sizes retain kind/scope/coverage, and Summary controls distinguish actual result language from a staged target. Embedded/paper/detail Save feedback now shares exact snapshot attribution; the interactive idle fixture is accurately labelled.

Final correction checks: workspace3, receipt5, language1, native8 and radio8 PASS groups (25 total). Native checks include24 rendered metadata variants across six heights, complete Q&A, staged Summary output, exact Book/Translation source code and bounded render failure. Earlier unchanged general-suite318 PASS and model/library/translation/shutdown evidence remain valid; they were not repeatedly rerun for presentation-only corrections.

Root inspected the final generated radio, compact Chinese paper, original-code composition and changed metadata/language views. Isolated native GUI checks cover Source menu, Expand/collapse, Save/Library/Open, retained book scope/draft, Escape/paste, Feed/Reader, settings/tuck restoration and window zoom/reflow. Final GUI Save from Summary controls changes paper to Saved. Native AX no longer exposes the persistent inactive Output/Book mode labels; Summary, Translation and both Library categories have the appropriate actionable controls.

One nonblocking accessibility Minor remains: a first-mounted immutable detail can briefly expose the inactive text label Translate to, which disappears after normal destination navigation. No hidden actionable picker was observed. Actual VoiceOver speech and system keyboard/accessibility settings were not changed or fully exercised; injected Reduce Motion tests passed. Live provider/capture/permission/menu-delivery acceptance remains separate.

The generated Book/Q&A direct-setter fixture may label its result Previous result because it retains the preceding synthetic reading lane. Normal book inference and saved-book restore update that lane correctly. This fixture-only label limitation does not establish a production defect; its code references/coverage remain accurate.

### Artifacts and verification

- Source: `fb28042`, on `feat/radio-reader-receipt`; retained locally, no merge/push/public release.
- App: `dist/receipt-preview/Catecho.app`, **0.14.0/build31**, original bundle/executable identity and unchanged translation Service declaration. Fixture marker absent from production metadata.
- Build: `./build.sh dist/receipt-preview` exited0;154 input hashes still match. Strict ad-hoc signature,17 resources,25 unchanged vendored upstream hashes and10 unchanged browser assets verified.
- Final render:32 PNGs/21 scenarios plus expanded views in `/private/tmp/CatechoReceiptReviewedFinal`; renderer exited0. Handoff copies: `dist/receipt-preview/article-Classic-en.png` and `radio-expanded-composition.png`.
- ZIP: `dist/Catecho-0.14.0-Reader-Receipt.zip` (4234799 bytes). ZIP integrity passed; extracted app signature and every app file match the reviewed build.
- SHA-256: `7482246621e4979b2b846ab81b1de71c4ebe4601ab509498fc2a1d476bcc516f`.

Build/render logs are `/private/tmp/receipt-final-reviewed-build.log` and `/private/tmp/receipt-reviewed-final-render.log`. Detailed scoped/final review and acceptance records remain in ignored `.superpowers/sdd/receipt-*-report.md`, `receipt-final-review.md`, `receipt-final-re-review.md`, `receipt-citation-review.md`, and `receipt-root-acceptance.md`. This page is the durable public handoff; no personal captures or private source text were used.

## Activation for user testing — 2026-10-31

At the user’s explicit request, the running translation-preview app quit with Command-Q; its process exited before the receipt-preview app opened. Verified only `dist/receipt-preview/Catecho.app/Contents/MacOS/LittleRadio` was running, with 0.14.0/build31 metadata and a valid strict signature. Revealed the radio and selected 閱讀 (Reader); Source, output language and Library controls are available. No capture or inference was started.

The existing Chrome native launcher’s app target changed from translation-preview to receipt-preview, with a private rollback copy retained. Installed native_host.py and video_jobs.py match the reviewed source; extension code, allowed origin and browser permissions are unchanged. Refreshed LaunchServices registration for this exact updated app path. No extension reload, new permission prompt, Applications replacement or live Chrome/Preview capture was performed. The actual new receipt and integrated workflows now await user testing.
