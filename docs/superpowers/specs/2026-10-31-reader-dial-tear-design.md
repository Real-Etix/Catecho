# Reader controls and detachable receipts

Approved by the user on 2026-10-31 after the third generated image. Implementation base: `267cae7` on `feat/radio-reader-receipt`. This extends the delivered 0.14 Reader; it does not replace its capture, inference, library or book architecture.

## Approved appearance

The [full board](../../images/reader-dial-tear-concept-v3-consistent-casing.png) and [casing detail](../../images/reader-dial-tear-v3-casing-detail.png) are the visual references. Earlier v1/v2 images are historical. The user identified inconsistent right shoulders in v2; use one shared path for the casing in every state.

Reader mode reuses the tuning dial and previous/next buttons to select a source. The screen names the selected source and presents the explicit Read, Translate or Choose scope action. Replace the native Source and output-language menus with an inset segmented Source / EN / 简 / 繁 language control. Translation offers its three valid target languages. Feed controls retain their existing behavior.

The bottom casing has a broad, shallow central relief, rounded ivory side shoulders and a rolled ivory lip. This is permanent in Feed and Reader, including idle. No front-facing black stripe. Paper is a separate layer behind the lip: its root is occluded by the casing, a short curved/shaded transition suggests the downward-facing exit, then the entire printed surface translates vertically down through a fixed clip. A mask that only reveals stationary content does not represent this feed. Idle and printing use precisely the same casing geometry. Preserve the existing 350 × 392 body and 374-point panel width where possible.

Copy / Save / Expand form one slim strip joined to the bottom of the paper, with light dividers and printed-style labels. The strip travels with the paper during feeding and detachment. Save is absent for questions and translation. Preserve actual result language, scope, partial/unreadable coverage, original references, full Copy and per-result Save feedback.

## Source staging and work ownership

Turning or stepping stages a source; it never captures, imports, reads the clipboard or starts AI. The explicit primary action invokes the existing ReaderController action. Busy work keeps Cancel available and finishing cancellation remains gated. If the user deliberately stages another source, its explicit primary action takes precedence over an old result's Retry; otherwise current operation controls and recovery remain available. Language staging applies to the chosen lane without changing the language of a completed result. Waiting captures/translations and detailed operation controls remain reachable without native Source selectors.

## Flip and paper timing

The user's final approval adds a timing correction: paper must not appear before the radio has finished flipping back to its front. Paper and its actions are hidden/noninteractive throughout either flip and during side-drag. Reveal is admitted by the current animation's actual completion, not a delay equal to its nominal duration or the target `settingsOpen` value. A generation/identity guard rejects stale completions after interruption, setup or Reduce Motion changes.

A new result that arrives while the back is shown keeps its print pending. Once the front is settled, feed it exactly once over the existing 1.8 seconds. An existing receipt returns after the completed flip without replaying its print. Reduce Motion makes the face settle and receipt appear immediately, without rotational or feed animation. Avoid resizing the radio back and forth solely because a face is in transition.

## Tear and desktop windows

Pull the top edge/corner of an attached receipt downward past a 32-point threshold to detach it. Short/cancelled gestures leave it attached. Offer an accessible Detach receipt action through a button or context menu as well. Tearing never saves or starts work.

Each detached slip owns an immutable ReaderReceiptSnapshot and a session-only floating NSPanel. Its top edge moves the window across screens; its close control dismisses that slip. The same snapshot cannot create duplicate panels: requesting it again raises the existing panel. A later result can print a new attached receipt while older slips stay unchanged. The detached current snapshot is suppressed on the radio, but remains available in the expanded Reader; closing the slip does not automatically reprint it. A later explicit Library reopen can still show its normal restored result. Do not silently evict slips or add persistence in this stage.

Copy, explicit Save, Expand and citation clicks act on the slip's snapshot, even after another result becomes current. Expand opens the shared Reader with that exact snapshot; source clicks focus its original source. Save feedback is keyed to snapshot identity, and Q&A/translation stay session-only. Closing, moving and quitting never delete Library entries. Window positions use visible screens without changing the radio's saved anchor. Shutdown closes owned panels and preserves the existing asynchronous job cleanup contract.

## Validation and delivery

Use synthetic sources and temporary stores, no live capture/provider calls. Cover source staging versus explicit actions, stale flip completion, pending print admission, Reduce Motion, unchanged casing geometry, tear threshold, duplicate windows, old-snapshot actions, new results after detach, closing/shutdown and screen placement. Render Classic/Flat and English/Simplified/Traditional, short-screen fallback and partial/book/translation metadata. Inspect actual native frames including early feed and completed paper.

Build the next isolated app as 0.15.0/build32 under `dist/reader-controls-preview`. Preserve the currently running 0.14 app, Chrome connection and system Service. No activation, profile changes, push, merge or Applications replacement is included in this implementation request.
