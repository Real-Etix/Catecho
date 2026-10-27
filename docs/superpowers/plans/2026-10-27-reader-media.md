# Catecho Media Reader Implementation Plan

> **For agentic workers:** Use subagent-driven-development task by task. The user authorized continuation of the established implementation plan. Keep reports in `.superpowers/sdd/media-*` and durable state in `docs/reader/MEDIA-STATUS.md`. Do not repeat completed first-stage tasks or request routine implementation permission again.

**Goal:** Summarize YouTube/Bilibili links and local audio/video through reused BiliNote extraction and local transcription, with timestamped source passages in Catecho.

**Architecture:** An isolated Python worker reuses pinned BiliNote modules. A cancellable Swift adapter validates its transcript and supplies the existing Codex summary provider. Native import actions use the existing reader lifecycle and presentation.

**Tech Stack:** Swift/AppKit/SwiftUI, Python virtual environment, BiliNote subset, yt-dlp, youtube-transcript-api, faster-whisper, FFmpeg.

## Global Constraints

- Apple Silicon, macOS 14+; preserve existing radio behavior, bundle identity and prior capture APIs.
- Explicit user actions only. No passive capture, browser cookie/profile import or background processing of new content.
- Only canonical HTTPS YouTube/Bilibili video URLs and explicitly selected local media are accepted. Other sites, playlists and indirect short-link domains are rejected with guidance.
- Request maximum 16 KiB; transcript JSON maximum 1 MiB; extracted text maximum 80,000 UTF-8 bytes; maximum 20,000 segments; maximum duration 7,200 seconds; local/downloaded media maximum 512 MiB. Reject invalid/over-limit input, never silently truncate.
- Media job timeout 900 seconds. Owned process groups must be cancelled, terminated and reaped before cleanup and app exit; retain cancelled/replaced jobs until cleanup completes.
- ASR runs locally using a preinstalled model. Do not download a model silently during an ordinary read action. Only transcript text reaches Codex.
- Tests use synthetic input and temporary state. No real screen, browser profile, private media, OS permission grant, installation over the existing app or public publishing.
- All reused source has pinned provenance and retained license notices. Python code/tests/caches stay outside the loadable Chrome extension package.

### Task 1: Reused extraction/transcription worker and setup

Own `ReaderMedia/**`, `Tests/ReaderMediaWorker/**`, `setup-reader-media.sh`, `test-reader-media-worker.sh`. Do not edit Swift/build/browser/global docs.

Interface: `worker.py --request REQUEST.json --output TRANSCRIPT.json --runtime RUNTIME_DIR`, with the exact JSON contracts in the design. Runtime interpreter is `RUNTIME_DIR/venv/bin/python3`; setup writes its explicit model path into `RUNTIME_DIR/config.json`. Swift supplies a private cwd, input/output absolute paths and process-group lifecycle. Worker must keep all transient source/media/config/log artifacts within that cwd; model cache/runtime only holds installed dependencies/model, never source media or transcripts.

- [x] Add failing tests before implementation. A fake modern subtitle snippet with `text='二分查找',start=12.5,duration=3.0` must become `{start:12.5,end:15.5,text:'二分查找'}`. Assert captions avoid media download/Whisper; absent captions cause download then Whisper; empty and invalid segments fail; unsupported URLs and oversized files fail before processing. Inject transport/engine boundaries, but exercise real reused normalization modules.
- [x] Vendor the necessary BiliNote subset from `work/bilinote-upstream` at the pinned revision. Retain `LICENSE`, write `UPSTREAM.md` and original-file SHA-256 inventory. Keep changes narrow and record each adaptation: module support paths/logging, modern snippets, no automatic model fetch, no user config/cookie reads, bounds. Do not copy the full app/server.
- [x] Implement worker orchestration around the reused classes. Validate scheme/host/video identity before invoking extractors; canonicalize accepted links. Enforce duration/size before and during download with yt-dlp metadata filters and progress hooks. Local files remain read-only; probe duration before ASR. Serialize plain transcript fields only, not raw model objects. Source titles must not reveal absolute local paths. Use a typed bounded error result or stable short stderr error; suppress upstream logging from source content.
- [x] Implement `setup-reader-media.sh` and runtime provisioning with pinned dependency versions verified available for Python 3.12/macOS ARM64. Support `--runtime PATH` for tests. Install only required packages, FFmpeg is discovered rather than installed globally. Install multilingual `base` model explicitly during setup; ordinary processing requires the local model path and cannot auto-fetch. Record readiness only after validation.
- [x] Run `./test-reader-media-worker.sh`. Test the real helper with installed imports and generated speech in an isolated runtime; distinguish these from fake network tests. Do not use real user media. Commit only owned files and report command/results, file provenance, pinned versions and runtime details to `.superpowers/sdd/media-task-1-report.md`.

### Task 2: Swift media contract and owned worker adapter

Own `Sources/Core/ReaderMedia.swift`, `Sources/Core/ReaderMediaProcess.swift`, minimal `Sources/Core/ReaderContent.swift`, `Tests/ReaderMediaCore/**`, `test-reader-media.sh`. Root implements this while Task 1's worker uses its disjoint files. Task 1 review remains the gate before native integration.

Interfaces:
```swift
struct ReaderMediaRequest: Codable, Sendable {
    let schemaVersion: Int
    let kind: String // url or file
    let value: String
    func validated() throws -> ReaderMediaRequest
}
protocol ReaderMediaReading: Sendable {
    func read(_ request: ReaderMediaRequest) async throws -> ReaderCapture
}
struct ReaderMediaProcess: ReaderMediaReading {
    init(pythonURL: URL, workerURL: URL, runtimeURL: URL, timeout: TimeInterval = 900)
    func read(_ request: ReaderMediaRequest) async throws -> ReaderCapture
}
```
Add `ReaderCapture.Kind.transcript` without changing schema version 1 or existing initializer signatures. `ReaderTranscript` decodes the worker contract, rejects nonfinite/negative/inverted/out-of-order times, empty text and limits; converts bounded groups into timestamped paragraphs `[HH:MM:SS–HH:MM:SS] text`. Do not derive timestamps from model output. Source-passage timestamp link creation is limited to validated video hosts; local files have no web URL.

- [x] Add failing tests: malformed schema, rejected localhost/javascript/plain-HTTP/playlist URL, local file regularity/size, mixed English/Chinese segments, exact ordered mapping, timestamp URLs preserving Bilibili part, byte limits and nonfinite/descending times.
- [x] Implement validation and deterministic grouping; preserve caption wording after whitespace normalization and enforce rendered input size before `ReaderDocument` construction. Reader source title includes method (captions or local transcription).
- [x] Add a fake worker subprocess fixture for output success, malformed/missing/oversized output, nonzero exit, timeout, cancelled launch, TERM-ignoring descendants and temp cleanup. The worker never accesses real media during these tests.
- [x] Implement the adapter using argument-vector spawning, isolated private cwd, process groups, bounded stdout/stderr/output, sanitized environment and awaitable cleanup. No shell interpolation. Capture only safe errors. Default runtime discovery is handled in the native integration.
- [x] Run `./test-reader-media.sh` and existing core tests; inspect the diff and commit. Record red/green evidence in `.superpowers/sdd/media-task-2-report.md`.

### Task 3: Native import actions, integration and handoff

Own `Sources/App/ReaderModel.swift`, `ReaderController.swift`, `ReaderView.swift`, new focused `ReaderMediaInput.swift`, minimal `DesktopController.swift`, `build.sh`, relevant test scripts/model/shutdown fixtures and developer docs after coordination.

Consumes Task 2's `ReaderMediaReading` and existing `ReaderSummarizing`. Add `ReaderModel.readMedia(_:using:)`; use its existing `ReaderOwnedWork` to own extraction and summarization as one task. Preserve generation checks and graceful shutdown. Retain current API behavior for all text captures.

- [x] Add deterministic model tests proving preparation→summary order, stale completion rejection, cancel/retry behavior, errors, language use and shutdown ownership. No real model calls in unit tests.
- [x] Add native Video link input and local audio/video file chooser. Explicit Submit starts work; merely opening/cancelling a chooser does nothing. Show `Preparing transcript…` until extraction finishes, then the existing summary progress. Source actions remain disabled while busy; Cancel remains available. Invalid new input must not leave a stale source eligible for Retry.
- [x] Show timestamped source passages and timestamp links for supported web video. Keep clear caption/local-transcription provenance and transcript-only scope. Do not add a saved library or broader UI redesign.
- [x] Bundle worker/vendor/license as resources with no tests/bytecode. Discover runtime at `~/Library/Application Support/CatechoReader/MediaRuntime/venv/bin/python3`; missing runtime offers the exact one-time setup command in actionable setup guidance. Do not auto-install during a read action.
- [x] Run native/core/worker/shutdown/package checks and build to `dist/media-preview` so the user's previously tested bundle stays intact. Render synthetic media loading/result/error states and inspect them. Run a generated-speech local ASR smoke and one synthetic transcript→Codex smoke if account access permits. Record live web-video checks separately; do not promise inaccessible platforms work.
- [x] Obtain component and final review, resolve material findings, update root/scoped guidance only for durable rules, finish `MEDIA-STATUS.md` and setup/provenance docs, package the new app under outputs and commit locally. No push or installed-app replacement.
