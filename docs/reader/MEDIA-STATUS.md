# Media reader status

Base `bb5bd74` · branch `feat/reader-media` · started 2026-10-27 (Asia/Shanghai).

## Active work: Chrome fallback — 2026-10-27

The user has now explicitly authorized Chrome when direct requests are rejected, while retaining Catecho link-pasting. Implementation starts from `41a2c56`; approved design/plan: [Chrome video design](../superpowers/specs/2026-10-27-chrome-video.md), [tasks](../superpowers/plans/2026-10-27-chrome-video.md). Browser guidance now permits narrowly scoped, one-shot app-initiated video jobs. Cookies remain in Chrome; no CAPTCHA automation or browser profile export. This path reads available captions; existing public audio/Whisper remains first.

Read-only Chrome investigation confirmed that the exact Stanford lecture plays for 1:18:32 in the current browser session. Its native Show transcript control exists, but the panel remained loading after one retry. This is playback evidence only, not complete transcript or end-to-end summary acceptance. Chrome’s own extension details show the existing registration still loads `BrowserExtension`, version 0.1.0; this update will preserve that installed ID and reload its current path. The packaged folder remains a separate clean distribution artifact. Native transport is committed at `396198f` and passed independent spec/quality review with no findings: 24 Python tests, focused Swift browser-job/media/model/core/input checks, plus the existing aggregate (318 PASS records and 29 login checks). The real input-modal harness used normal desktop access with synthetic clipboard storage. New native preview `dist/chrome-preview/Catecho.app` builds and passes strict/deep signing verification; existing media resources match source and contain no caches. Chrome extraction is committed at `7b2c92e` with reviewed corrections `bf34cc6` (single watch-recovery attempt and malformed-caption fallback). Component review is approved after fixes. Final Node run: 30/30; Python: 24/24; packaging: 2/2; actual Chrome DOM fixture passed. Runtime assets match the generated package. The new preview is now running; native-host registration points to it using the existing extension ID, and Chrome visibly reloaded version 0.2.0. User approved optional access for both providers; the YouTube prompt has been granted. A real paste of the submitted lecture launched the job and requested the correct permission. Caption/summary outcome and Bilibili permission are still being checked; no new live summary is claimed yet. Older builds remain available.

The following sections record earlier milestones and constraints at those times. The prior statement that a Chrome fallback needs authorization is superseded by the user’s latest request.

Direct-link corrections are complete and reviewed through `7ff0860`. Real YouTube and Bilibili links both passed the production Swift transcript adapter and live Codex summary/citation validation. The user explicitly chose to keep link-pasting inside Catecho; no Chrome-click fallback was added. See [access correction evidence](ACCESS-FIX.md) and the follow-up sections below. Earlier failed public probes in this record are historical.

Command–V follow-up: the user found that pasting into the video-link dialog failed. This was reproduced and corrected; the newest native build target is now `dist/paste-preview` (see the follow-up section below).

Open acceptance issue: the user's public Stanford lecture link `XSfmOH_xVSU` remains blocked by YouTube's browser/sign-in verification on this connection. This was reproduced on the current build after the paste fix. See the final section; do not generalize the earlier successful YouTube sample to all public links.

The user authorized continuation of the original implementation sequence after completing the first-stage manual tests. Next stage is BiliNote video/audio extraction → existing Codex adapter → Catecho timestamped TLDR. See [design](../superpowers/specs/2026-10-27-reader-media.md) and [plan](../superpowers/plans/2026-10-27-reader-media.md).

- Research complete: upstream `90940fde4d224d0f69ad99674f4af0a1ea52d3c4`, MIT. Main API includes upstream LLM generation, so use a narrow pinned downloader/transcriber subset. Known snippet-object timestamp compatibility fix required.
- Task 1 worker/setup/provenance: complete and reviewed (`89d74ed`, `1514898`). Thirteen deterministic tests pass; generated-speech local ASR passes with pinned Python 3.12 / faster-whisper / PyAV dependencies. Original upstream hashes verified.
- Task 2 Swift contract/process adapter: complete and reviewed (`2f7c178`, `4a20c44`, `25def46`). Descendants must stop before completion/temporary cleanup; immediate-return regression passed.
- Task 3 native integration: complete and reviewed (`0e2432c`, `128ae56`). Model and after-parent-exit shutdown tests passed; synthetic media loading/result/setup-error views inspected. The final preview build, whole-stage review, bundled-worker smoke, signature and ZIP verification passed. Reviewed implementation: `7303bac`; no remaining review findings.
- Existing working app and browser setup stay available. New build target is `dist/media-preview`.
- Default Application Support runtime setup completed. Real Swift adapter → generated-speech ASR → timestamped document → live Codex English TLDR passed.
- Initial public access probes: YouTube `jNQXAC9IVRw` requested sign-in/bot verification and supplied no duration; Bilibili `BV1BM411G7TU` returned HTTP 412. Neither initial extraction succeeded. Missing-duration messaging and current YouTube JS dependencies were corrected in `ffaa992`. The subsequent direct-link corrections and successful live checks are recorded below. No browser cookies/profile were read.

## Verification ledger

| Check | Evidence |
| --- | --- |
| Worker fixtures | 36 passing after direct-link corrections; independent caption provenance, real yt-dlp typed rejection/header propagation, Bilibili page identity/part/duration checks, preview rejection, bounded anonymous bootstrap and existing limits/cleanup |
| Media core | Request and transcript validation, Unicode/timestamp grouping, safe source links; fake subprocess failures, output bounds, timeout, immediate descendant termination and temp cleanup passed |
| Existing reader core | `./test-reader.sh` passed |
| Native model | Preparation → summary order, stale completion, cancellation/retry, selected output language, input/reset behavior, interrupted setup readiness checks passed |
| Quit cleanup | `./test-reader-shutdown.sh` passed with normal macOS process inspection; media launcher/descendant and temp cleanup checked after parent exit |
| Existing application | `./test.sh` exited 0 with 318 PASS records and no warnings/errors |
| Real media + AI | Generated speech passed through local ASR/live Codex. Public YouTube captions and Bilibili audio also passed the production Swift adapter and live Codex; details below |
| Preview UI | Native loading/result/setup-error images rendered with synthetic data and inspected; no screen/clipboard read |

Generated speech is synthetic input; it is separate from manual native chooser testing and from external-site availability. No private recording, browser profile or cookies were read during verification.

## Known limits

Video links require accessible public content without imported browser/account cookies. Public YouTube and Bilibili samples now pass on this network. Other videos can still require login, subscriptions or regional access, and provider/CDN behavior can change. A successful sample is not a guarantee for every link. The earlier missing-duration response and downloader rejection errors now preserve accurate access/duration/size guidance.

Local files and captions cover speech/text, not frames or diagrams. Current limits are 512 MiB, two hours, 80,000 rendered transcript UTF-8 bytes and 15-minute preparation. Summaries use Codex online; local ASR uses the installed base model. Source citations identify passages and do not guarantee factual accuracy.

First-stage macOS and Chrome manual acceptance remains recorded in STATUS.md. New media chooser/timestamp and cancellation flows should be tried by the user with their own accessible content. Full books, TikTok/Douyin, persistent saved library and automatic hover inference remain outside this stage.

## Runtime and dependency correction

Installed the private runtime at `~/Library/Application Support/CatechoReader/MediaRuntime`. Setup pins Python dependencies, the multilingual base-model revision and `yt-dlp-ejs==0.8.0`, discovers existing Node 22+ and records its absolute path. Existing Node v24.18.0 and FFmpeg were used; no global Node/FFmpeg install was performed. Node is explicitly enabled for yt-dlp and remote component fetching is disabled. The model is fetched only during setup. Native setup guidance resolves to the setup script in the app bundle, including after moving the app.

At the original media handoff, 18 worker tests passed, including the typed oversized-ASR error correction in `7303bac`; the preceding 16-test suite also passed in the installed default runtime. Removed redundant test fixture assignments identified by component review. The updated direct-link build has 36 passing worker tests, matching bundled sources, no Python bytecode/caches/tests, and a verified strict/deep ad-hoc signature.

## Completed handoff — 2026-10-27

Whole-stage review approved at `7303bac`, with no remaining findings. The final minor fix maps oversized ASR to `too_large` and shorter-media guidance; it has a synthetic 80,001-byte regression. Native code was built after the readiness preflight fix, then the three changed Python/provenance resources were refreshed and the app re-signed. Final resource/source comparison, strict/deep signature and ZIP integrity checks passed.

- App: `dist/media-preview/Catecho.app`. The previous `dist/Catecho.app` remains available.
- ZIP: sibling `Catecho-Media-Reader.zip` in the task outputs folder. SHA-256: `95dba4c20e39f2ea0deb7c4705297748df201350fb73904411d3faaa61cce80b`.
- The previous Context Reader ZIP still matches SHA-256 `13211c892a9020ae9a2316662b2dff87a75cb17b045b774709f551d10e6943d4`.
- `READER_MEDIA_WORKER=<app>/Contents/Resources/ReaderMedia/worker.py ./test-reader-media-live.sh` passed with generated speech through the actual bundled worker before the final error-only correction; source matching and focused tests verified that correction.
- Public-link recheck after Node/EJS provisioning: both sample URLs returned accurate access-unavailable guidance. Public-site success remains unverified; local-file ASR plus real Codex summary is verified.
- Changes are committed locally on `feat/reader-media`. No merge, push, publication or installed-app replacement occurred. No previous manual setup was repeated.

Implementation is complete for this media stage. Start with [MEDIA.md](MEDIA.md) for usage. The remaining acceptance is user-operated media input and accessible content; future saved-library/full-book work is a separate stage. Do not restart this implementation or repeat completed permission tests.

## Direct-link correction handoff — 2026-10-27

Code: `bfa95cf` independent caption access/localized URLs, `f31f782` bounded public Bilibili page path and typed download rejections, `e35ac4a` preview completeness checks, `7ff0860` full HTTP audio-range requests. Both independent review findings were fixed and their focused follow-ups approved. Root AGENTS.md remains the durable guide; investigation and verification details belong in ACCESS-FIX.md.

- YouTube `dQw4w9WgXcQ`: 61 caption segments → 8 timestamped passages → live Codex TLDR with 3 valid cited points (English requested).
- Bilibili `BV1BM411G7TU`: full public lecture audio → local ASR → 18 timestamped passages → live Codex TLDR with 4 valid cited points (Simplified Chinese requested). This uses the actual private production worker environment and Swift/Codex adapters. No transcript, media, session-cookie values or signed audio URLs were retained in Git.
- Worker tests: 36 passed. Swift media contract/process-cleanup tests passed. Existing application suite: 318 PASS records, exit0, no warnings/errors. App compilation passed. Bundle files exactly match source/setup/provenance; no bytecode/cache/test artifacts. Strict/deep signature and ZIP integrity checks passed.
- Updated app: `dist/access-preview/Catecho.app`. Updated ZIP: sibling `Catecho-Video-Access-Fix.zip`; SHA-256 `4f845b8a45214ae5c2a1f4ddb41bb8fc6d57f320426defacb3823601c4aa50d1`.
- Previous Context Reader and Media Reader ZIPs retain the hashes recorded above. No installed-app replacement, browser configuration change, dependency reinstall, push, merge or publication occurred. Quit the existing app before opening the updated copy, then use Context Reader → Video link.

## Command–V follow-up — 2026-10-27

Base `a47ebc6`. The accessory application had no nib-provided main Edit menu, so the standard Command–V event did not reach the video-link field editor. `ReaderMediaInput.videoLink()` now installs responder-chain Cut/Copy/Paste/Select All menu actions once before presenting the dialog. Existing main-menu entries are preserved. Quit uses the same `NSApp.terminate` path as the existing app control and retains the delegate's cleanup behavior.

`test-reader-media-input.sh` uses the actual production modal and `NSApplication.sendEvent`. Its field editor substitutes only synthetic clipboard storage; it never reads or changes the system clipboard. With normal macOS desktop access, the regression failed before the fix and passed afterward for Command–V/A/C/X, committed input, repeat presentation and Cancel. Sandboxed event dispatch produced system-service errors and is not acceptance evidence. Existing `test-reader-native.sh` also passed. Video extraction/backend code is unchanged from the verified direct-link build.

Focused review found no production issue. Its minor test observation was addressed by clearing the synthetic clipboard before Command–C and checking the copied value immediately; the final native regression passed. Release-style build, strict/deep signature, exact media-resource/source comparison and ZIP integrity checks passed. Current app: `dist/paste-preview/Catecho.app`; sibling ZIP: `Catecho-Video-Reader.zip`, SHA-256 `993c2b77e9dc8d7090e859cd164719b4f0a13e28ff2f121649f6e961b320c899`. Earlier app builds and packages remain available. No OS permission, browser setup, runtime install or backend change is required.

## User-supplied YouTube lecture — unresolved 2026-10-27

Base `6c869b6`. User supplied `https://www.youtube.com/watch?v=XSfmOH_xVSU` (Stanford CS231N Spring2025 Lecture17: Robot Learning) after receiving `access_unavailable`. Confirmed that the running app is `dist/paste-preview/Catecho.app`, its four relevant media modules exactly match source, and its signature verifies.

Bounded public diagnostics reproduced `RequestBlocked` from youtube-transcript-api and an explicit sign-in/bot-verification response from yt-dlp. The public watch page returned HTTP200 but its player response was `LOGIN_REQUIRED`, with no verified duration or captions. A separately exposed public transcript endpoint returned HTTP400 with zero transcript segments. No browser profile, cookies, account credentials or private clipboard content were read. No new extraction workaround or successful summary is claimed for this lecture.

The installed 1.2.3 subtitle dependency is not being upgraded speculatively: upstream1.2.4 release notes describe proxy-username and documentation corrections, not a remedy for this player rejection. Existing verified sample behavior and the paste fix remain valid; anonymous access is insufficient for this newly tested link.

A possible next design preserves the user's paste-only Catecho UI but delegates only the explicitly pasted YouTube URL to Chrome automatically, with cookies remaining inside Chrome. It would require a separate authorization/design change: the current browser guide permits capture only from browser actions and the extension has only `activeTab` access, not persistent YouTube access. This browser-session path is not implemented, enabled or verified. Do not silently import cookies, broaden permissions, automate a CAPTCHA or replace the video with unrelated material.
