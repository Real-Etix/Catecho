# Chrome-assisted video transcripts

Approved direction: the user asked to use Chrome when YouTube/Bilibili reject Catecho's separate connection. They previously chose pasting links inside Catecho; no per-video extension action should be required after one-time site permission setup.

## Behavior

The existing public media worker remains first. Only its typed `access_unavailable` failure for a supported video URL starts Chrome. The installed companion opens a temporary job page and a video tab for that exact link. It uses the user's normal browser session to obtain available captions, then returns the existing validated transcript format to Catecho and Codex. Cookies stay in Chrome. This phase reads captions, not browser audio or frames. Existing public audio/Whisper remains available before this fallback.

Chrome may still require sign-in or human verification. Never solve or bypass that automatically. A browser job has a 180-second deadline; clear errors distinguish missing setup, denied site permission, verification, unavailable captions, cancellation and timeout. Do not summarize a title, description, comments, or a partial transcript as video speech.

## Access and ownership

No cookies/history/debugger permissions, no profile inspection/export, no remote scripts, no every-site access. Add only optional host access to `https://www.youtube.com/*`, `https://www.bilibili.com/*`, `https://api.bilibili.com/*`, `https://*.hdslb.com/*`. Request these only through a user gesture on the job page, for the chosen provider. App-driven jobs are admitted solely from private local request files, never arbitrary URLs passed from web pages. Existing browser action text capture is unchanged.

Use the existing Chrome native host, not a network listener. Installer writes private `CatechoReader/native-host/browser.json` with schemaVersion 1 and extensionID. App opens `chrome-extension://ID/video-job.html#<lowercase UUID>`. The ID is configuration, the job ID is an unguessable one-shot capability. No content is passed through launch arguments.

## Wire and file protocol (binding)

Root: `~/Library/Application Support/CatechoReader/BrowserJobs`; tests inject their own root.
Each UUID directory is owned mode 0700; JSON files are regular owned mode 0600, single-link, opened without following symlinks. Fixed names only: `request.json`, `response.json`, `cancel.json`, `closed.json`. Atomic writes; no traversal, stale requests, unknown versions, unbounded allocation or source content logs. Request exists before launching Chrome.

Request: `{schemaVersion:1, jobID:<UUID>, sourceURL:<validated canonical video URL>, createdAt:<Unix seconds>, expiresAt:<Unix seconds>}`. Maximum lifetime 180 seconds, at most 5 seconds future clock skew. Requests <=4096 bytes. Video URLs and selected Bilibili part must agree through extraction. There is no arbitrary file path in the protocol.

Native video messages: `{type:"video-job", operation:"claim"|"status"|"complete"|"fail"|"closed", jobID, ...}`.
- claim returns `{ok:true, request:<request>}`. A job can be claimed only once per host connection. It must be unclaimed by another connection (exclusive owned claim lock). The connection retains ownership until disconnect.
- status returns `{ok:true, cancelled:<Boolean>}`; cancellation includes missing request, cancel marker, or expiry.
- complete carries `transcript` plus `duration` (verified full video seconds); validates source, method `captions`, nonempty ordered segments, 7200-second duration maximum, all segment bounds, 20,000 segments, <=80,000 UTF8 text bytes and <=1MiB JSON response. Writes response `{ok:true, transcript, duration}` atomically only if job remains live. The Swift consumer validates again, including rendered transcript limit.
- fail carries `error` from fixed codes: `chrome_permission`, `chrome_verification`, `chrome_no_captions`, `chrome_navigation`, `chrome_timeout`, `chrome_failed`. Writes `{ok:false,error}` if still live; never logs provider text.
- closed writes `{ok:true}` to closed.json after owned tab cleanup. It is allowed after cancellation/expiry. Returns `{ok:true}`.
Every response includes the request's operation. Invalid input returns sanitized errors. Native video session loops over framed messages while the port lives, max message 1MiB; existing capture messages retain their current 256KiB limit and one-shot behavior. EOF before a result writes sanitized failure if still live. No `open -a` on video messages.

The extension service worker owns native port and video tab; a runtime port from video-job page starts and owns that worker job. Native port keeps MV3 alive. Page closure cancels; browser close disconnects. On app Cancel/Quit, Swift writes cancel.json and waits up to 5 seconds for closed.json, then removes only its own directory. Extension polls status every 500ms, treats errors/missing native connection as cancellation, stops extraction and closes only its owned, still-matching video tab. Native host disconnect releases claim. Never close a preexisting user tab; if user navigates the created tab elsewhere, stop without capturing/closing that unrelated page. Normal finish closes owned video and job page after acknowledgement; retain useful verification/permission guidance on errors where appropriate. Forced browser/process termination cannot guarantee graceful cleanup and is documented separately.

## Extraction

YouTube: bind canonical ID to location and player data; require actual full duration <=7200. Pause owned video. Try player caption tracks with ordinary browser fetch; if a browser add-on has altered the exposed player object, a bounded same-origin fetch of the current watch page may recover its matching player response without exporting session data. Fall back to the site's Show transcript UI/data. Prefer full transcript renderer data (timestamped initialSegments); reject continuations/partial rendering rather than assuming current visible rows are complete. No arbitrary content scripts that execute source instructions. Caption URL fetches stay on allowlisted YouTube hosts; no export of signed URLs.

YouTube chapter compatibility: complete `initialSegments` may contain non-spoken `transcriptSectionHeaderRenderer` markers. Accept only exclusive plain-object header entries with nonempty numeric start/end bounds satisfying `0 <= start < end`, `start <= verified duration` and `end <= min(7200 seconds, verified duration + 1 second)`; the one-second allowance accounts for rounded chapter metadata only; they do not become caption text. Validate real cues with their existing precedence and timing rules even if a header key is also present. Reject unknown siblings, true continuation markers, malformed entries and header-only lists. Count all raw entries before filtering; preserve all existing limits.

Bilibili: bind BVID, selected p, CID and full selected-page duration using __INITIAL_STATE__/player data. Fetch ordinary player subtitle metadata in the page's browser session and allowlisted hdslb subtitle JSON; no token forgery or hidden cookie export. Missing/blocked captions produce specific error, preserving existing public Whisper fallback semantics.

Bilibili URL compatibility: accept the observed `/video/`, `/zh-Hant/video/` and `/en/video/` routes. Preserve the submitted locale and selected part in the canonical source, stripping tracking parameters. Treat redirects among these three routes as the same video only when origin, BVID and selected part agree; use the same rule for cancellation and owned-tab cleanup. Keep arbitrary path prefixes unsupported. The public audio helper retains its established Traditional Chinese page request while binding the result to the submitted source. The yt-dlp extractor input drops the locale to match that extractor's existing route contract; neither adaptation changes transcript provenance.

Both: `ReaderTranscript` schema 1, original canonical sourceURL, truthful title/language, method captions, start/end/text segments. Bound downloads/time/bytes and validate before crossing native boundary. No persisted real transcript fixtures.

Native formatting retains all validated caption words. Keep the normal 600-byte/30-second paragraph targets when the rendered result fits. If timestamp overhead alone exceeds the 80,000-byte limit, try 1,200-byte/60-second and then 2,400-byte/120-second grouping; gaps over five seconds still split paragraphs. These targets do not split an individual cue. Preserve the existing `[HH:MM:SS–HH:MM:SS]` timestamp format and source seek links. Validate every raw cue before grouping and reject if no bounded representation fits; no truncation or increase to the raw/rendered limit.

## Verification

Synthetic unit tests cover actual parsers, identity/part/duration, no captions, malformed/oversized/partial data; orchestration with injected Chrome APIs covers permissions, cancel, timeout, navigation, disconnect and owned-tab cleanup. Python tests cover framing, claim, cancellation, expiry, traversal/symlinks/hardlinks and response validation. Swift tests cover typed fallback routing, private job lifecycle, cancellation, timeout, source mismatch, missing setup and limits. Existing browser capture/media/native tests remain green. Live Chrome acceptance is separate evidence, starting with user link XSfmOH_xVSU and Bilibili BV1BM411G7TU. Do not claim live success from fixtures.

## API references checked during implementation

- [Chrome native messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging): framed JSON and persistent connectNative ports.
- [Service worker lifecycle](https://developer.chrome.com/docs/extensions/develop/concepts/service-workers/lifecycle): native port ownership keeps a worker active during a bounded job.
- [Optional permissions](https://developer.chrome.com/docs/extensions/reference/api/permissions): request provider access from an explicit gesture; optional additions do not disable an existing extension on update.
- [Extension resource navigation](https://developer.chrome.com/docs/extensions/reference/manifest/web-accessible-resources): avoid exposing the job page to arbitrary web origins; verify OS-initiated navigation separately.
