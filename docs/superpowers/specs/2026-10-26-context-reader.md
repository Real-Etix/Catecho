# Catecho context reader design

## Accepted scope

The user approved a Catecho integration after discussing selected-text capture, screen-area capture and browser capture as the first stage. They explicitly requested well-maintained agent guidance for efficiency and traceability. The existing radio is the interface; no separate web dashboard is required.

## First-stage behavior

- Explicit menu/shortcut actions read selected text from a supported native app, clipboard text, or an interactively selected screen region.
- A companion Chromium extension captures a page or selection only through its action, context menu or shortcut, then hands text to Catecho through native messaging.
- A compact native reader panel displays capture title/scope, source text, one-sentence TLDR, cited key points, language choice, progress, cancel and retry.
- English, Simplified Chinese and Traditional Chinese summary output are available. UI labels follow Catecho's chosen language where practical.
- Codex CLI is the initial replaceable backend. The app runs it as a child process with explicit restrictions, bounded input/output, timeout and cancellation. The existing CLI sign-in is reused; no copied auth files or embedded keys.
- Screen capture uses local OCR. No screen image is uploaded. Unsupported apps can use explicit clipboard capture. Imported full books, video/audio processing, persistent libraries and automatic hover inference are outside this first stage.

## Contracts and limits

Browser/native capture JSON: `schemaVersion: 1`, `kind: "selection" | "page" | "screen" | "clipboard"`, `title: String`, `text: String`, optional `sourceURL: String` (HTTP/S only). Maximum transport JSON is 256 KiB; text maximum is 80,000 UTF-8 bytes. Oversized inputs are rejected with an actionable message rather than silently summarized partially.

The core normalizes captured text into numbered source passages. Summary JSON has `tldr: String`, `points: [{text: String, sourceIDs: [Int]}]`. Referenced passage IDs must exist. The UI displays the actual passages; these checks establish valid references, not factual entailment.

## Implementation decisions

- D1: Keep the backend inside Catecho's process lifecycle, with cancellable Codex child processes. No always-on HTTP server is needed.
- D2: Keep native capture, inference and presentation separate. Browser native-host transport is independent of the UI.
- D3: Browser native host writes bounded request files to a private inbox and launches Catecho; the running app consumes and removes requests. This handles both already-running and cold starts.
- D4: Hover does not capture or invoke AI. Explicit reading actions prevent accidental requests and unpredictable work.
- D5: Use synthetic previews and fixtures; live OS permission flows need a user-operated acceptance check. Do not replace the installed app during development.
- D6: Start from local clean revision `f1082af`; keep the original checkout unchanged. Worktree branch `feat/context-reader` lives in this chat's outputs.
- D7: Retain cancelled/replaced jobs until cleanup completes and defer application termination until all owned work drains. Run local OCR as an owned helper process so it can be stopped during shutdown without relying on an in-process Vision call to return; images remain local.

## Evidence required

Deterministic coverage for input validation, reference validation, provider success/failure/timeout/cancel, queue consumption and browser transport. Existing regression suite and release build must pass. Inspect native preview renderings. A live Codex test may use synthetic content only; record whether it actually ran successfully. Do not claim a browser or permission flow was exercised unless it was.
