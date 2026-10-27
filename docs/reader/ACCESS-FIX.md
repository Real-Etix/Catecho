# Direct video access correction — 2026-10-27

Base `47dee2b`, existing `feat/reader-media` worktree. The user requested fixes to direct YouTube/Bilibili links and reports both sites normally play in Chrome. Keep the approved paste-link UI, explicit capture, limits and no browser-cookie import. This is a correction to the existing media stage.

## Evidence and design

- The worker currently requires yt-dlp metadata before trying its independent subtitle fetchers. YouTube `dQw4w9WgXcQ` succeeds via the subtitle API (61 segments; matching player `videoDetails.videoId`; `lengthSeconds=213`, playability OK), while a separate downloader path can fail. This is a concrete unnecessary dependency.
- YouTube `jNQXAC9IVRw` and `aircAruvnKk` currently hit request/login blocks. A subtitle success must not be generalized to every video.
- Bilibili sample video `BV1BM411G7TU` returns HTTP412 from the webpage and view API; observed the same error through native Chrome UI. A second public video `BV1GJ411x7h7` also returns412. Anonymous homepage session returns200 but does not restore those video/API requests. The isolated curl_cffi0.17 browser-compatible transport makes no difference; do not add an unhelpful dependency. Existing user browser cookies/profile were not read.
- No configured environment/system proxy was discovered in the diagnostic check. No network settings were changed.

Preferred fix: captions provide their own matching video identity and full duration, validated before returning transcript. Only absent captions need download/ASR. Reject mismatched identity, unknown duration, >7200s, and existing transcript size bounds. Do not use the last caption time as proof of full video duration. Preserve existing downloader bounds for actual downloads.

Bilibili investigation continues against its current public metadata API; any remaining external block must be reported accurately, not marked fixed. Do not add paid proxies, silently export cookies, fabricate transcripts or bypass user-facing login/CAPTCHA challenges.

## Implementation plan

1. Add failing focused tests for player identity/duration capture, long/mismatched metadata, and working captions despite blocked downloader metadata.
2. Update bounded YouTube subtitle transport to retain only validated public player metadata, and include duration/video identity in transcript provenance. Keep resource closure, timeout and byte limits.
3. Change worker orchestration to prefer independently validated captions; keep bounded download/ASR fallback and accurate error codes. Apply any Bilibili correction only with concrete evidence.
4. Run focused regression tests, a live accessible YouTube URL through the actual Swift adapter, and the relevant Bilibili check. Review the diff, refresh bundled source, sign/verify/package and update this record.

No new UI or permissions are required for the confirmed YouTube correction. Public website behavior is separate from deterministic fixture results.
