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
| Synthetic native acceptance and reviewed build | Task 4 candidate built; native initial citation focus needs closure, whole-stage review and ZIP pending |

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

Finish Task 4 native visual/interaction inspection, whole-stage review from `96164b7`, and final artifact verification before ZIP delivery. Preserve the active 0.13.0/build30 app and existing Chrome connection; build the new native UI into a separate receipt-preview directory. Do not restart completed translation or other stages. [Translation status](TRANSLATION-STATUS.md) records the active delivery evidence.


## Task 4 candidate

The native fixture helper is `Sources/App/RadioReceiptPreview.swift`, outside Reader-only compile globs. Main dispatches only explicit `--render-receipts` / `--reader-receipt-preview` or the fixture-only plist marker. The production Desktop initializer is unchanged; an optional fixture initializer supplies generated models and bypasses integrations. The existing login-item preview guard also recognizes this fixture. Readings and Books expose Save-only feedback, so later Library search/removal errors cannot appear beside an older snapshot as its Save result.

[Usage and verification commands](RECEIPT.md#synthetic-verification) describe the 21-frame matrix, exact original-code reference expansion, native composition and interactive fixture entry points. Build target: `dist/receipt-preview/Catecho.app`, version 0.14.0/build31, original bundle/executable identity and Service declaration. The production plist must not include the fixture marker. No activation or Chrome/Service registration change is part of this candidate.

Task 4 logs and review handoff are in `.superpowers/sdd/receipt-task-4-report.md`. Passing synthetic tests does not establish live capture/permissions/provider or full accessibility acceptance. Final build/resource/signature checks, whole-stage review SHAs and ZIP hashes will be added after independent review.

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


### Acceptance finding to close

Native generated frames request the exact original Book/Translation source IDs and verify their code payloads, but the first scroll after mounting can stop before the requested passage is fully visible. Verify paper citation → fresh expanded Reader, then correct/cover initial post-layout focus if confirmed. Until this is closed, the code-reference frames and composition are diagnostic, and exact-reference visual acceptance is pending. Task 4 did not change the shared detail's scroll implementation.
