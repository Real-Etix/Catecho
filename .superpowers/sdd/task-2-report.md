# Task 2 — native context reader

Implemented on `feat/context-reader`, using the reviewed ReaderContent / ReaderCodex interfaces and root-owned ReaderInbox API.

## Changes

- Separate ReaderCapture, ReaderModel, ReaderView and ReaderController components; small radio/menu/Main integrations.
- Explicit selected-text AX capture reads the last external application's PID before showing/focusing the reader. AX trust is requested only from that action; a missing/unsupported selection offers Read Clipboard.
- Explicit clipboard read; interactive `/usr/sbin/screencapture` region arguments, local Vision text recognition, cancellation as an ordinary nil result, and private temporary directory removed by defer. Only text enters ReaderDocument / Codex.
- Carbon Cmd+Option+R registration; unavailable registration has an actionable panel notice. No accessibility permission is needed to register a hotkey.
- Provider discovery checks executable files in ~/.local/bin, /opt/homebrew/bin, /usr/local/bin, then Codex.app resources. Model accepts any ReaderSummarizing implementation.
- Model cancels previous work and rejects stale/cancelled completions. Language changes re-summarize the retained excerpt. Errors support retry; sources remain numbered and selectable; summary copy retains citations.
- One-second inbox count refresh. Automatic consumption only while no document is displayed and no capture/inference runs. Next capture explicitly advances queued browser captures, preserving unread results and cancelled/error excerpts.
- Floating 470×650 cream/ink/sage native panel, native keyboard-accessible buttons/picker, Escape dismissal, progress, cancel, retry, output language, source scope, TLDR, key points, passages and copy. The radio opens it through an App-layer callback.
- `--render-reader <directory>` branches before constructing DesktopController, uses synthetic model states and existing native rendering helper, never initializes capture/backend/inbox/preferences.

## Verification

Red: `./test-reader-native.sh` failed because ReaderModel.swift did not exist. Tests were written first.

Green: `./test-reader-native.sh` exited 0: cancel, late completion suppression, provider failure, retry, Traditional Chinese output language, invalid language rejection and invalid input all pass with an injected actor fixture, without AI calls.

`./build.sh > /tmp/catecho-native-build.log 2>&1` exited 0 and signed the local dist/Catecho.app. Added Vision and Carbon framework links; installed app untouched.

`dist/Catecho.app/Contents/MacOS/LittleRadio --render-reader /tmp/catecho-reader-previews` initially exited 134 under the restricted sandbox. Crash evidence was NSApplication initialization / `_RegisterApplication`, before preview code. The same command rerun with desktop access exited 0 and rendered all four fixtures. Visually inspected idle, loading, result and error PNGs with view_image; controls, source citations, progress/retry and pending count are legible without overlap. These are isolated NSHostingView renders, not screen captures.

## Remaining acceptance checks

User-operated OS checks remain: Accessibility allow/deny and app selection support, Screen Recording allow/deny/restart behavior, region cancellation/OCR with a real chosen area, global hotkey conflict registration, native VoiceOver/tab traversal, browser launch into an already-running/cold app. No real screen or clipboard was read for verification, no permissions granted, no live provider invoked, no extension installed.

The full existing regression suite and integrated browser tests are root-owned integration verification.

## Integration review follow-up

Root review found two state issues. Added regression coverage before correction: a runtime failure at `Failed capture must clear previous source` proved that failed new capture retained the old document. Capture failures now clear document and summary; retry and language changes cannot re-summarize old content. Provider failures still retain their own source through retry.

Added deterministic ReaderInboxArrival tests for 0→1, unchanged polls, 1→2, dequeue and a subsequent arrival. Newly queued explicit browser requests now reveal the retained reader with Next/count once. Unchanged polling does not reopen a deliberately hidden panel. Reveal is deferred while interactive region capture is running, so it cannot enter the selected screen region.

Final follow-up `./test-reader-native.sh` exited 0 with capture-failure and queue-arrival regressions included. Final `./build.sh` exited 0 on the reviewed source; one intervening compiler attempt correctly stopped because ReaderController.swift was edited during compilation, then a clean rerun passed. `git diff --check` passed.
