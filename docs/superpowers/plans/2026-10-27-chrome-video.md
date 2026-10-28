# Chrome video fallback implementation plan

> **For agentic workers:** use subagent-driven-development. Work in the current `feat/reader-media` checkout; preserve all previous builds.

**Goal:** Keep Catecho's paste-link workflow when public video requests are rejected, by reading available captions inside the user's Chrome session.

**Global Constraints**

- Binding design and exact protocol: `docs/superpowers/specs/2026-10-27-chrome-video.md`; read it before coding each task.
- Explicit submitted video only; no cookie/profile export, CAPTCHA automation, all-site access, background surveillance, or browser audio capture. Chrome captions are not guaranteed for every video.
- Existing native capture, media worker, app cleanup and UI behavior must remain compatible. Tests use synthetic data; live user-video acceptance is a separate root task.
- Error code fallback only after `access_unavailable`, never any arbitrary worker error or local file.
- Update scoped guidance to reflect the user's authorization. Use TDD for new boundaries; preserve unrelated files. No install/permission grant during tests.

### Task 1: Native job transport and Swift fallback

Scope: new `BrowserExtension/video_jobs.py`, `BrowserExtension/native_host.py`, `BrowserExtension/install_native_host.py`, Python tests; new `Sources/Core/ReaderBrowserVideo.swift`, `Sources/Core/ReaderMediaFallback.swift`; narrow changes to ReaderError, ReaderMediaProcess failure code, Sources/App/ReaderMediaInput.swift; focused Swift tests and test script. You may add small private filesystem helpers. Do not edit JS, manifest, packager, docs or guides; root owns those.

- [x] Read design and scoped guides. Follow exact protocol. Implement reusable Python VideoJobSession for an explicitly provided root; native_host routes only type video-job to a persistent bounded session, legacy capture remains one-shot. Test first framing/expired/unclaimed/claimed-by-other/cancel/disconnect/symlink/hardlink/oversize/source mismatch/duration and complete-after-cancel.
- [x] Installer copies video_jobs.py and writes private browser.json `{schemaVersion:1,extensionID}` in the native-host support directory, rejects unsafe existing destinations. Existing extensionID restriction/manifest remains.
- [x] Add optional `code: String?` default nil to ReaderError and populate typed media failure codes.
- [x] Swift ReaderBrowserVideo implements ReaderMediaReading, injected support root, clock/deadline/launcher for tests. Use Foundation and an async Sendable launcher closure; AppKit launcher belongs in ReaderMediaInput. Validate config/read job responses securely before use. Async poll sleeps are cancellation-aware. Cancel/timeout waits bounded cleanup acknowledgement before deleting owned directory. No detached unowned task survives return.
- [x] ReaderMediaFallback wraps public and Chrome readers, and uses Chrome only for URL requests whose public worker fails access_unavailable. Native ReaderMediaInput.reader() returns protocol/composite; open only job URL in Google Chrome with NSWorkspace.OpenConfiguration, do not run AppleScript. Chrome missing/setup errors actionable. Keep runtime preflight behavior.
- [x] Add focused deterministic Swift harness (`Tests/ReaderBrowserVideo/main.swift`, `test-reader-browser-video.sh`) for routing, success, failed launch, missing config, malicious result, cancellation and cleanup; inspect existing test scripts for compilation conventions. Verify Python, Swift, existing media/core/native tests appropriate to touched files. Commit scope only; self-review and report RED/GREEN evidence.

### Task 2: Chrome job orchestration and video extraction

Scope: new BrowserExtension video-job.html/video-job.mjs/video-reader.mjs/video-orchestrator.mjs, worker.mjs, manifest.json, JS and DOM fixture tests, packager asset list and Tests/BrowserPackage. Do not modify Task 1 files, docs/guides or Swift.

- [x] Implement optional host permissions and one-time job-page enable button using the provider-specific subset in the design; no all_urls/cookies/history. Page connects to background; background claim is authoritative. Display source URL and preparing/verification/no-caption errors with plain DOM textContent; never inject source HTML. Job-page origin/sender path must match own extension.
- [x] Background module owns native persistent port and created video tab. Preserve existing page capture flow. Match responses by operation (only one native request in flight); normalize failed native messages. Status polls and extraction are cancellable. Native port keeps worker alive. Cancel, page disconnect, native disconnect, timeout, navigated source, success/failure all stop reads and clean only job-owned still-matching tabs, then closed acknowledgement. Page can show error without starting a new job automatically.
- [x] Extract in MAIN world on the created video tab with a self-contained serializable function. YouTube ordinary caption fetch plus native transcript UI/data fallback; Bilibili __INITIAL_STATE__ selected-page metadata plus ordinary player subtitle fetch. Verify full identity/duration and limits before producing transcript, not from last cue. Reuse pure parser helpers via exported functions or function factory without remote dependencies. Use bounded fetch and full transcript evidence, no partial DOM summary. Return typed pending/error/success states to an abortable orchestrator poll, no unbounded in-page loops.
- [x] Test meaningful synthetic parsing for both providers, Chinese, source mismatch, multipart, duration excess/missing, incomplete continuation, no-captions, oversized input. Fake Chrome orchestration tests for permission setup, cancellation before/after creation, tab navigation, native error and success; actual DOM fixture checks if useful. Add runtime assets to allowlisted packager with corresponding regression. Increment version to 0.2.0.
- [x] Run JS/Python/browser packaging regression tests; commit scope only, self-review, record RED/GREEN evidence and any live-site assumptions for root acceptance.

### Task 3: Integration and user acceptance (root-owned)

- [x] Update BrowserExtension/AGENTS.md and setup/media/status docs with authorized boundary, configuration/permissions and honest caption-only limitation.
- [x] Run native build, relevant aggregate tests, package extension to existing dist/ReadWithCatecho, preserve prior builds; strict signature and ZIP checks.
- [x] Review whole change, fix important findings with focused reruns.
- [x] Update existing native host registration for known installed extension ID and new app path only with existing explicit setup authorization, keep Chrome permission approval user-operated if required. Reload existing extension; no new unrelated installation.
- [x] Test the exact submitted YouTube URL and a Bilibili link through production path, compare site/access/caption availability, and separate verified success from residual provider limitations. Restart Catecho into updated separate preview using graceful shutdown.
- [x] Record commits/tests/live results and leave clean local branch; no push/merge/install to Applications.

Acceptance completed 2026-10-27: `6c19a7b` validates and omits proven blank legacy cues; `507a5b7` regroups dense transcripts losslessly within the unchanged limit. Independent follow-up reviews passed. Both provider Chrome-only capture/Codex checks and both native Video link submissions produced summaries. Native preview was rebuilt/signed/reopened; input checks passed with normal desktop services. Details, limits and archive hash are in `docs/reader/MEDIA-STATUS.md`.

### Follow-up: chapter headings — 2026-10-28

Base `87712b0`; user sample `ddCt_T7MNOA`. Numeric-only live evidence confirms 600 speech cues + 8 chapter headings, no continuation pages. Scope: reader parser/regressions and accurate native no-captions error wording; no new audio-capture feature or limit expansion.

- [x] Add synthetic regression and accept validated chapter metadata while preserving all real cues, partial-data rejection and bounds.
- [x] Review focused change; package/reload existing companion; rebuild/sign separate native preview.
- [x] Test exact link through production Chrome capture/Codex and normal native Video link flow; record actual outcomes, clean owned diagnostics, update status and local commits.

Completed 2026-10-29: `93afd3e` recognizes chapter headings and corrects the native error wording; `9abffc9` permits one second of rounding only for excluded chapter ends. Both scoped reviews passed. Final regression evidence: 59 reader / 81 aggregate JavaScript, native browser-video harness and two packaging checks. Exact-link production capture accepted 65,559 UTF-8 bytes in 138 timestamped passages; real Codex TLDR/citation validation and a separate native Video link submission passed. The preview was rebuilt/signed/reopened, archive checked and owned diagnostic tabs closed. Full evidence and current archive hash are in `docs/reader/MEDIA-STATUS.md`.

### Follow-up: Bilibili English URL — 2026-10-29

Base `4e55217`; user sample `BV1Qcpq62Eak` uses `/en/video/`. Production input validation rejected the exact link before network access. Chrome played the English route; the same video's unlocalized route returned HTTP 412. Preserve the locale through the existing pipeline rather than rewriting the source to the blocked route.

- [x] Reproduce validation failure; add failing synthetic tests for input canonicalization, worker/downloader routing, native-host source validation, Chrome locale redirects and owned cancellation/cleanup.
- [x] Add only the known `en` locale to existing validators; preserve provenance, parts, limits and permission scope. Verify 84 JavaScript tests, 38 media-worker tests, 25 browser-host tests, native media/browser-video harnesses and two packaging checks.
- [x] Rebuild/sign preview, update the existing native host and reload companion; test exact link live, record remaining provider limitations, clean owned tabs and commit local changes.

Exact-link acceptance: Chrome metadata/subtitle request succeeded but returned zero caption tracks in the tested session. The separate normal native paste-link flow completed through public audio/local ASR and displayed a Chinese Codex TLDR with timestamped sources. Preview build/signature, package equality and ZIP integrity passed. Reader left open with the successful result; owned Chrome tabs closed. Evidence and current archive hash are recorded in `docs/reader/MEDIA-STATUS.md`.
