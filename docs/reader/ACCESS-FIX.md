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

## Updated evidence

Chrome subsequently played the same Bilibili video, logged out, at `/zh-Hant/video/BV1BM411G7TU/`. Python requests to that exact route still returned412. Browser playback therefore establishes availability in that browser session, not acceptance of the app's separate connection. The public WBI signing bootstrap was available but signed view metadata still returned412; no WBI or HTTP-client workaround was added without successful evidence.

The direct YouTube correction passed through the production Swift adapter and live Codex: `dQw4w9WgXcQ` ->61 caption segments ->8 timestamped passages ->TLDR plus3 valid cited points. No transcript content is recorded in this document. Other YouTube URLs still have normal site-access limits.

Regression evidence: new tests first failed because captions were gated by blocked downloader metadata and player provenance was missing. After correction they pass. Localized URL tests first failed in Python and Swift, then passed while retaining part and timestamp source links. A proposed caption-412 fail-fast was rejected during review because it would block a potentially independent download path; the final code permits one bounded fallback attempt. The full Swift media validation/process-cleanup tests passed.

The user explicitly chose to keep link-pasting inside Catecho only. Do not add an extension-click workflow or import Chrome cookies.

## Bilibili public-page path

Further bounded probes of Bilibili's public anonymous-session issuer (`/x/frontend/finger/spi`, also used in the open yt-dlp proposal <https://github.com/yt-dlp/yt-dlp/pull/16889>) returned two server-issued anonymous cookies. With that fresh in-memory session, the standard page and view API still returned412, but the official `/zh-Hant/video/` page returned200. Its embedded JSON identified the requested BV/CID and full526-second duration, and supplied three audio tracks; a4096-byte audio-range request returned206. No random fingerprints, profile cookies, account login, CAPTCHA interaction or upstream patch installation were used.

Implement a bounded public-page fallback for Bilibili download only: request that official page, bootstrap a fresh anonymous session once on412 or missing playback, decode embedded JSON without executing scripts, verify BV/part/CID/full-duration agreement and reject restricted or preview-only sources. Pass only validated audio formats into existing yt-dlp download/size/deadline handling, then local ASR. Preserve the user's source URL. Keep ordinary yt-dlp extraction for pages without supported embedded audio. Add synthetic rejection/resource-cleanup tests before implementation and verify a real transcript through Swift/Codex before claiming success.

The first integration attempt revealed that a200 page can omit `__playinfo__` before anonymous-session issuance. The first implementation retried only412 and therefore still failed. A focused synthetic regression reproduced both this omission and the requirement to reject known restricted pages before retrying; both now pass. Worker suite:34 tests, including real yt-dlp filter behavior, page metadata binding, missing/incorrect parts, full-duration checks, unsafe media URLs, bounded response cleanup and one-time anonymous bootstrap. Live end-to-end validation is still pending at this revision.

Independent review found a fallback error-code regression: yt-dlp filter rejection could return metadata without a file, which became `too_large`. A real-yt-dlp synthetic regression reproduced it. Typed filter/progress errors now preserve `too_long`, `too_large` and `access_unavailable`;24 worker tests passed after the correction.

Public-page implementation review found an additional synthetic completeness gap: a consistent `timelength` could coexist with a shorter DASH duration or an explicit `试看` preview label. The regression first failed; the parser now rejects either contradiction. All35 worker tests pass. The complete public audio downloaded successfully (5,851,553 bytes) in a private temporary directory and was removed after the probe; this is separate from the still-running production-adapter/ASR/Codex validation. Swift media core and all318 existing application tests passed, and the separate `dist/access-preview` app compiled and signed.

The remaining production-worker failure was traced to audio-CDN HTTP567 after page metadata succeeded. A controlled probe against the exact same selected track/URL returned567 for ordinary GET and206 for a range request. This rules out changing Catecho's private HOME/environment as a remedy. Added `Range: bytes=0-` to validated public audio formats; yt-dlp handles the full stream with its existing bounds/resume logic. The header regression failed before the correction and passed after it; all36 worker tests now pass. The related upstream issue <https://github.com/yt-dlp/yt-dlp/issues/17847> also documents this CDN status, but the implementation decision is based on the local same-URL probe.

## Final acceptance

At `7ff0860`, the actual private Swift adapter completed the Bilibili sample: full audio → local ASR → 18 timestamped source passages → live Codex TLDR with 4 valid cited points, with Simplified Chinese requested. This replaces the earlier failed attempts as current acceptance evidence. The earlier live YouTube test supplied 8 timestamped passages and 3 cited points. No browser interaction is part of either production flow.

The independent reviewer confirmed the preview correction and the range-header propagation with no remaining findings in those changes. All 36 worker tests, Swift media tests, 318 existing application tests, app build, exact bundle/source inventory, strict/deep signature and ZIP integrity checks passed. The `dist/access-preview` binary includes the localized Swift URL correction; final Python/provenance resources were refreshed after the last narrow fixes and the app was re-signed. See MEDIA-STATUS.md for artifact paths and SHA-256. Access-dependent/private/subscriber-only links remain outside the verified public samples.
