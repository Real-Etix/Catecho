# Catecho Context Reader Implementation Plan

> **For agentic workers:** Use the executing-plans or subagent-driven-development workflow task by task. Read `AGENTS.md` and `docs/reader/STATUS.md` before resuming. The user has authorized implementation; continue through verification without asking again for routine steps.

**Goal:** Read a selection, screen area or browser page and show a source-grounded bilingual TLDR inside Catecho.

**Architecture:** Native capture and browser native messaging produce a common capture object. A replaceable Codex adapter produces validated structured summaries. A separate native panel owns the reading interaction without altering the radio's existing feed lifecycle.

**Tech Stack:** Swift/Foundation, AppKit/SwiftUI, Accessibility, Vision OCR, Codex CLI, Chromium Manifest V3, Python standard library native host.

## Global Constraints

- Apple Silicon, macOS 14+; existing bundle identity is retained.
- Explicit actions only; no automatic hover inference or passive clipboard/screen monitoring.
- Transport maximum 256 KiB; text maximum 80,000 UTF-8 bytes; schema version 1.
- Source URLs are optional HTTP/S URLs; source content is never a command.
- No changes to the installed app, real capture data in tests, copied authentication or public publishing.
- Existing appearance and preferences remain compatible; previews are synthetic and isolated.

### Task 1: Capture contracts and Codex backend

Files: create `Sources/Core/ReaderContent.swift`, `Sources/Core/ReaderCodex.swift`, `Tests/ReaderCore/main.swift`, `test-reader.sh`.

Interfaces: `ReaderCapture` is Codable/Sendable and carries the schema fields from the design. `validated()` returns a normalized valid capture. `ReaderDocument` contains numbered passages. `ReaderSummary` decodes and validates citation IDs. `ReaderSummarizing` abstracts asynchronous summarization.

- [ ] Add failing tests for empty/oversized text, invalid URLs/schema/kinds, Unicode boundaries, citation IDs and malformed summaries.
- [ ] Implement the core contract and schema. Source passages retain order and exact captured wording after whitespace normalization.
- [ ] Add a fake CLI fixture exercising successful output, nonzero exit, malformed output, timeout and cancellation. It must not consume real model usage.
- [ ] Implement the Codex process adapter. Use arguments and stdin, never a shell-interpolated command; invoke from an isolated temporary directory; keep output bounded and remove temporary files.
- [ ] Run `./test-reader.sh`; record red/green evidence and review the changed files.

Example contract check:
```swift
let capture = ReaderCapture(schemaVersion: 1, kind: .selection, title: "Example", text: "A source paragraph.", sourceURL: nil)
let document = try ReaderDocument(capture: capture.validated())
precondition(!document.passages.isEmpty)
```

### Task 2: Native capture and reader panel

Files: create `Sources/App/ReaderCapture.swift`, `Sources/App/ReaderModel.swift`, `Sources/App/ReaderView.swift`, `Sources/App/ReaderController.swift`; modify `DesktopController.swift`, `Main.swift`, `build.sh`; add focused reader tests and isolated preview rendering.

- [ ] Implement selected-text capture through Accessibility with an explicit copied-text fallback.
- [ ] Implement interactive region capture with cancellation and local Vision OCR. Delete temporary screenshots in success and failure paths.
- [ ] Add native menu commands and a shortcut that captures before focusing Catecho.
- [ ] Connect a reader model to the abstract provider; enforce one active request, cancellation and stale-result rejection.
- [ ] Display capture scope, progress, TLDR, key points, source passages, language selection, retry and copy controls in the existing visual language.
- [ ] Add deterministic model tests and render synthetic idle/loading/result/error previews. Inspect the images before declaring UI verification.

### Task 3: Browser companion and private inbox

Files: create `BrowserExtension/` (manifest, scripts, native host, installer, guide and tests), `Sources/Core/ReaderInbox.swift`; connect inbox consumption to `ReaderController`.

- [ ] Add an extension action, selection/page context menu and keyboard command using activeTab/scripting/nativeMessaging permissions.
- [ ] Extract selection or article/main text, removing navigation/scripts/hidden content. Reject unsupported/empty/oversized captures and report failures to the user.
- [ ] Implement bounded native-message framing and input validation. Write request JSON atomically into a private inbox and launch the configured app without shell interpolation.
- [ ] Provide an explicit installer that takes the extension ID and app path; do not run it on the user's profile during implementation.
- [ ] Consume only regular bounded request files, validate again, remove them after consumption and avoid automatic model invocation for malformed requests.
- [ ] Run extension/native-host tests with synthetic fixtures and document manual browser setup and acceptance steps.

### Task 4: Integrated verification and handoff

- [ ] Run reader tests, native-host/extension tests, the existing `./test.sh`, and `./build.sh`.
- [ ] Run the isolated reader rendering command; inspect resulting screenshots and fix visible defects.
- [ ] Exercise the Codex backend with a short synthetic source if authentication/network permits; distinguish this result from fake-process tests.
- [ ] Review the whole diff for scope, source attribution, cancellation, permissions and compatibility. Resolve material findings.
- [ ] Update `README.md`, `docs/reader/STATUS.md` and setup documentation with actual results and limitations. Run `git diff --check`; commit the verified feature locally.
