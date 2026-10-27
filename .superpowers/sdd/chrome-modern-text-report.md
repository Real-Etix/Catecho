# Chrome modern transcript text compatibility report

## Change

`transcriptSegmentViewModel` now reads a string-valued top-level `simpleText` field when that own property is present. Presence has precedence over the view-model's legacy `snippet`: malformed values and empty strings produce an empty cue and fail the existing whole-transcript validation. If the field is absent, the existing snippet parser remains available. `transcriptSegmentRenderer` continues to read only its snippet.

The implementation leaves complete-list and continuation checks, cue identity, timestamps, duration, byte limits, and segment bounds unchanged. It does not fetch another endpoint or add browser permissions.

## Evidence

- The implementation scope and upstream evidence are from `.superpowers/sdd/chrome-modern-text-brief.md`; the brief cites the upstream `transcriptSegmentViewModel` format at `https://raw.githubusercontent.com/ak3ilb/youtube/main/src/engine/browser-transcript.ts` (inspected 2026-10-27), with text stored directly at `item.simpleText`.
- `node --test BrowserExtension/tests/video-reader.test.mjs` — PASS, 38 tests. The new synthetic English and Chinese view-model cues preserve text and timing; legacy renderer/view-model snippet fixtures still pass; malformed, null, object-valued, and empty direct fields reject; a renderer's unsupported top-level field is ignored; continuation rejection remains covered.
- The focused test initially failed on direct-text success and malformed-field rejection before the parser change. Existing diagnostic assertions were updated to use malformed values while still verifying bounded, numeric-only shape diagnostics.

## Limits

This verifies compatibility using fixtures through the production `readVideoPage` path. It does not establish that this field caused or fixes the currently observed live YouTube failure; live inspection remains pending.

## Follow-up fix

Renderer selection has precedence when an entry contains both renderer and view-model properties. The direct `simpleText` path now follows the selected representation, so an unsupported renderer top-level field cannot override or invalidate its snippet. Dual-property fixtures cover both string and malformed renderer values while confirming the renderer snippet remains authoritative. The focused reader suite passes with 39 tests after this fix.
