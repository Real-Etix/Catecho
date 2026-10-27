# Media reader status

Base `bb5bd74` · branch `feat/reader-media` · started 2026-10-27 (Asia/Shanghai).

The user authorized continuation of the original implementation sequence after completing the first-stage manual tests. Next stage is BiliNote video/audio extraction → existing Codex adapter → Catecho timestamped TLDR. See [design](../superpowers/specs/2026-10-27-reader-media.md) and [plan](../superpowers/plans/2026-10-27-reader-media.md).

- Research complete: upstream `90940fde4d224d0f69ad99674f4af0a1ea52d3c4`, MIT. Main API includes upstream LLM generation, so use a narrow pinned downloader/transcriber subset. Known snippet-object timestamp compatibility fix required.
- Task 1 worker/setup/provenance: complete and reviewed (`89d74ed`, `1514898`). Thirteen deterministic tests pass; generated-speech local ASR passes with pinned Python 3.12 / faster-whisper / PyAV dependencies. Original upstream hashes verified.
- Task 2 Swift contract/process adapter: complete and reviewed (`2f7c178`, `4a20c44`, `25def46`). Descendants must stop before completion/temporary cleanup; immediate-return regression passed.
- Task 3 native integration: complete and reviewed (`0e2432c`, `128ae56`). Model and after-parent-exit shutdown tests passed; synthetic media loading/result/setup-error views inspected. The final preview build and resource/signature verification passed; whole-stage review and packaging remain pending.
- Existing working app and browser setup stay available. New build target is `dist/media-preview`.
- Default Application Support runtime setup completed. Real Swift adapter → generated-speech ASR → timestamped document → live Codex English TLDR passed.
- Public access probes: YouTube `jNQXAC9IVRw` requested sign-in/bot verification and supplied no duration; Bilibili `BV1BM411G7TU` returned HTTP 412. Neither live extraction succeeded. Missing-duration messaging and current YouTube JS dependencies were corrected in `ffaa992`. No cookies/profile were read.

## Verification ledger

| Check | Evidence |
| --- | --- |
| Worker fixtures | 16 passing after the YouTube dependency follow-up; modern subtitle objects, caption preference, fallback, bounds, POST transport and Bilibili part rejection |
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

Final default-runtime worker suite: 16 tests passed. Removed redundant test fixture assignments identified by component review. App resources match current source, contain no Python bytecode/caches/tests, and strict/deep ad-hoc signature verification passed.
