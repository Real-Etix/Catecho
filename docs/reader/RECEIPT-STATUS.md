# Radio / receipt integration status

Started: 2026-10-31 · Base: `0998a1d` · Branch: `feat/radio-reader-receipt`

## Current state

Design review only. The user wants the reading features aligned with Catecho's radio and a TLDR receipt emerging from its bottom. They selected a short attached receipt plus expanded reading view and approved creating/opening a visual mockup.

The proposed [design](../superpowers/specs/2026-10-31-radio-reader-receipt-design.md) covers all existing capture modes, media, books/Q&A, detailed translation and local Library. Its remaining layout and behavior need user review before an implementation plan. No production Swift, extension code, installed app or user data changed.

The first review requested a more realistic receipt. Revised the mockup with a narrower thermal-paper strip, printed monospace text and centered masthead, subtle grain/edge shading, an irregular tear and Copy/Save/Expand below the paper. The next review identified that the paper appeared below the radio instead of emerging from its hole. Corrected the sheet origin, shell/slot stacking and animation clip. Full-result layout and existing backend scope remain unchanged. Overall design approval is still pending.

A later review found movement too fast and the paper/slot connection blurred. Changed the feed from 0.42-second rapid ease-out to a steady 1.8-second motion. Removed combined-surface/paper drop-shadow filters and the paper's broad upper inset shadow; the slot uses sharp contact lines and paper has defined sides.

Latest review: the sheet did not emerge from the middle of the black opening. Separated the dark cavity from a narrow contact lip, placed the cavity behind the sheet, and anchored the paper/animation clip to its vertical midpoint. The lower half of the opening now visibly surrounds the paper, with equal left/right dark margins. Native implementation is still awaiting overall design approval.

## Discovery and preview evidence

- Inspected existing radio/materials/placement and Reader, Book, Library and Translation presentation paths.
- Reused the incumbent Classic/Flat cream, sage and ink design; generated mockup content only.
- Interactive browser mockup is local, in ignored `.superpowers/brainstorm/84086-1793380971/content/`, with a [versioned standalone copy](prototypes/radio-reader-receipt.html) and [layout image](../images/reader-radio-receipt-concept.jpg). It is a design aid, not production code or native acceptance evidence.
- Browser inspection covered article/book layouts, book-question routing, Chinese translation, staged language changes, Library search/no-match and saved-book category, Classic/Flat styling and compact paper. No application tests or native window acceptance are claimed for this design-only change.
- Spec self-review checked scope, explicit actions, typed queues, result/source identity, Save boundaries, screen fit, localization and the existing translation-panel guidance that must change only after approval.
- The short-receipt choice is approved; the overall written design remains proposed. Preserve these distinct approval states.
- The thermal-paper revision is `radio-receipt-thermal-v1.html` in the local companion, with the versioned prototype updated to match. Inspected the English article and compact Chinese translation in the browser; the printed area is distinct from its controls.
- Slot attachment revision: `radio-receipt-slot-v1.html`. Before correction, the sheet started below the opening and the casing covered a 7-pixel band below it; both browser attachment checks failed. After correction, the sheet starts at the aperture, remains visible immediately below its lip, and is clipped at the aperture during the feed animation. Layer ordering and source-menu visibility pass. Added a preview-only Replay paper feed control; it makes no AI request.
- Motion revision: `radio-receipt-motion-v2.html`. Browser inspection confirms 1.8-second linear motion, changing sheet position inside the slot clip, and no combined/paper drop-shadow filters or upper paper inset shadow. The browser preview remains separate from the running native app.
- Current companion revision: `radio-receipt-center-exit-v1.html`. Before correction, the sheet's entry was not at the aperture midpoint and the whole black bar covered it. After correction, the browser measures exact vertical midpoint alignment, zero horizontal center difference, equal 11-pixel side margins, cavity below paper and a separate 1-pixel lip at the entry. The clip is anchored to the same midpoint.

## Next action

Collect feedback on the visual mockup and written design. After approval, use the writing-plans workflow, retain focused native components and update durable guidance only for the approved presentation contract. Do not restart completed translation or other stages. Existing 0.13.0/build30 remains active; [translation status](TRANSLATION-STATUS.md) records its delivery evidence.
