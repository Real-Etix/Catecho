# Chrome caption text compatibility

Base: `944b794`.

`fullTranscript` now extracts only string-valued `snippet`, `content`, `simpleText`, `text`, or `runs[].text` fields. It maps every initial cue, including empty or malformed text, without coercing objects; the existing complete-list, continuation, bounds, and source validation remains in place.

Coverage: English and Chinese `simpleText`, string snippet, plain-text `text` wrapper, legacy `content` and `runs`, object-valued text rejection, and unchanged continuation rejection. This establishes fixture compatibility only; it does not establish which representation occurred in the live lecture.

RED: `node --test BrowserExtension/tests/video-reader.test.mjs` — 29 passed, 1 failed at the new supported-shape test (`error` instead of `success`).

GREEN: `node --test BrowserExtension/tests/video-reader.test.mjs` — 30 passed, 0 failed. `git diff --check` passed.

Final review fix (base `dff9f0f`): `runs` extraction now accepts a cue only when every run is an object with string-valued `text`; malformed runs invalidate the whole cue instead of silently dropping text. All-valid runs preserve their concatenated text. Regression coverage includes object-valued, null, numeric, and null-run entries mixed between valid text runs.
