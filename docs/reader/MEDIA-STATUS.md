# Media reader status

Base `bb5bd74` · branch `feat/reader-media` · started 2026-10-27 (Asia/Shanghai).

The user authorized continuation of the original implementation sequence after completing the first-stage manual tests. Next stage is BiliNote video/audio extraction → existing Codex adapter → Catecho timestamped TLDR. See [design](../superpowers/specs/2026-10-27-reader-media.md) and [plan](../superpowers/plans/2026-10-27-reader-media.md).

- Research complete: upstream `90940fde4d224d0f69ad99674f4af0a1ea52d3c4`, MIT. Main API includes upstream LLM generation, so use a narrow pinned downloader/transcriber subset. Known snippet-object timestamp compatibility fix required.
- Task 1 worker/setup/provenance: complete and reviewed (`89d74ed`, `1514898`). Thirteen deterministic tests pass; generated-speech local ASR passes with pinned Python 3.12 / faster-whisper / PyAV dependencies. Original upstream hashes verified.
- Task 2 Swift contract/process adapter: complete and reviewed (`2f7c178`, `4a20c44`, `25def46`). Descendants must stop before completion/temporary cleanup; immediate-return regression passed.
- Task 3 native integration: complete and reviewed (`0e2432c`, `128ae56`). Model and after-parent-exit shutdown tests passed; synthetic media loading/result/setup-error views inspected. The final preview build, whole-stage review, bundled-worker smoke, signature and ZIP verification passed. Reviewed implementation: `7303bac`; no remaining review findings.
- Existing working app and browser setup stay available. New build target is `dist/media-preview`.
- Default Application Support runtime setup completed. Real Swift adapter → generated-speech ASR → timestamped document → live Codex English TLDR passed.
- Public access probes: YouTube `jNQXAC9IVRw` requested sign-in/bot verification and supplied no duration; Bilibili `BV1BM411G7TU` returned HTTP 412. Neither live extraction succeeded. Missing-duration messaging and current YouTube JS dependencies were corrected in `ffaa992`. No cookies/profile were read.

## Verification ledger

| Check | Evidence |
| --- | --- |
| Worker fixtures | 18 passing after the YouTube dependency and limit-error follow-ups; modern subtitle objects, caption preference, fallback, bounds, POST transport and Bilibili part rejection |
| Media core | Request and transcript validation, Unicode/timestamp grouping, safe source links; fake subprocess failures, output bounds, timeout, immediate descendant termination and temp cleanup passed |
| Existing reader core | `./test-reader.sh` passed |
| Native model | Preparation → summary order, stale completion, cancellation/retry, selected output language, input/reset behavior, interrupted setup readiness checks passed |
| Quit cleanup | `./test-reader-shutdown.sh` passed with normal macOS process inspection; media launcher/descendant and temp cleanup checked after parent exit |
| Existing application | `./test.sh` exited 0 with 318 PASS records and no warnings/errors |
| Real media + AI | `./test-reader-media-live.sh --codex` passed using generated speech, installed default runtime, production Swift adapter, local ASR and live English Codex summary/citation validation |
| Preview UI | Native loading/result/setup-error images rendered with synthetic data and inspected; no screen/clipboard read |

Generated speech is synthetic input; it is separate from manual native chooser testing and from external-site availability. No private recording, browser profile or cookies were read during verification.

## Known limits

Video links require public access without imported cookies. Live public-site probes did not succeed on this network: YouTube requested sign-in/bot verification; Bilibili returned HTTP 412. The initial YouTube missing-duration response incorrectly appeared as “too long”; this was corrected to an access error in `ffaa992`. These are not successful platform acceptance tests.

Local files and captions cover speech/text, not frames or diagrams. Current limits are 512 MiB, two hours, 80,000 rendered transcript UTF-8 bytes and 15-minute preparation. Summaries use Codex online; local ASR uses the installed base model. Source citations identify passages and do not guarantee factual accuracy.

First-stage macOS and Chrome manual acceptance remains recorded in STATUS.md. New media chooser/timestamp and cancellation flows should be tried by the user with their own accessible content. Full books, TikTok/Douyin, persistent saved library and automatic hover inference remain outside this stage.

## Runtime and dependency correction

Installed the private runtime at `~/Library/Application Support/CatechoReader/MediaRuntime`. Setup pins Python dependencies, the multilingual base-model revision and `yt-dlp-ejs==0.8.0`, discovers existing Node 22+ and records its absolute path. Existing Node v24.18.0 and FFmpeg were used; no global Node/FFmpeg install was performed. Node is explicitly enabled for yt-dlp and remote component fetching is disabled. The model is fetched only during setup. Native setup guidance resolves to the setup script in the app bundle, including after moving the app.

Final worker suite: 18 tests passed, including the typed oversized-ASR error correction in `7303bac`; the preceding 16-test suite also passed in the installed default runtime. Removed redundant test fixture assignments identified by component review. App resources match current source, contain no Python bytecode/caches/tests, and strict/deep ad-hoc signature verification passed.

## Completed handoff — 2026-10-27

Whole-stage review approved at `7303bac`, with no remaining findings. The final minor fix maps oversized ASR to `too_large` and shorter-media guidance; it has a synthetic 80,001-byte regression. Native code was built after the readiness preflight fix, then the three changed Python/provenance resources were refreshed and the app re-signed. Final resource/source comparison, strict/deep signature and ZIP integrity checks passed.

- App: `dist/media-preview/Catecho.app`. The previous `dist/Catecho.app` remains available.
- ZIP: sibling `Catecho-Media-Reader.zip` in the task outputs folder. SHA-256: `95dba4c20e39f2ea0deb7c4705297748df201350fb73904411d3faaa61cce80b`.
- The previous Context Reader ZIP still matches SHA-256 `13211c892a9020ae9a2316662b2dff87a75cb17b045b774709f551d10e6943d4`.
- `READER_MEDIA_WORKER=<app>/Contents/Resources/ReaderMedia/worker.py ./test-reader-media-live.sh` passed with generated speech through the actual bundled worker before the final error-only correction; source matching and focused tests verified that correction.
- Public-link recheck after Node/EJS provisioning: both sample URLs returned accurate access-unavailable guidance. Public-site success remains unverified; local-file ASR plus real Codex summary is verified.
- Changes are committed locally on `feat/reader-media`. No merge, push, publication or installed-app replacement occurred. No previous manual setup was repeated.

Implementation is complete for this media stage. Start with [MEDIA.md](MEDIA.md) for usage. The remaining acceptance is user-operated media input and accessible content; future saved-library/full-book work is a separate stage. Do not restart this implementation or repeat completed permission tests.
