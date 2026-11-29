# Context reader status

Initial-stage base: `f1082af` · Initial branch: `feat/context-reader` · Started: 2026-10-26 · Updated: 2026-11-01 (Asia/Shanghai).

## Unpublished review fixes · 0.15.1 (33), base `b488abf`

The Information dashboard now shows an unavailable cache breakdown for positive input with a missing counter. Accounting regressions cover output-only events, duplicate legacy IDs, cache migration and replay. The selection command rejects blank or missing text before page extraction. Both inbox lanes skip JSON-named directories and preserve their contents.

The synthetic receipt preview injects generated inputs and a fixture provider. A separate live-input trial remains available. Screen selection hides its presenting panel, restores the previous state on cancellation, reveals the result or error after cleanup, and keeps the window hidden during shutdown.

Verification used an isolated copy of this worktree. `./test.sh` passed with 343 PASS records, `node --test BrowserExtension/tests/*.test.mjs` passed all 90 tests, and `./test-reader-inbox.sh` passed seven groups. The native executable built by `./test-radio-receipt-preview.sh` ran with desktop access and reached its final assertion group using synthetic inputs. The signed temporary build also rendered 21 generated receipt scenarios plus their expanded and composition views. Real screen capture, live inference, installation and publication were outside this trial.

## Local Information preview · 2026-11-29

Built from 0.15.1 (33), base `b488abf`, with the full-radio cache breakdown. Open `dist/cache-information-preview/Catecho.app` for the isolated synthetic preview. Its distinct bundle identity, memory stores and generated usage keep it separate from the regular radio. The preview opens directly on Information / Codex.

The offline suite passed with 324 PASS records. The native Information test generated eight frames across integrated Classic/Flat, three languages, standalone Codex and news. Navigation, status and hardware caption passed their existing bounds checks in both English appearances. The delivered preview passed strict signature verification. Selecting the idle physics chat showed 4.1M total, 2M cached and 2M uncached at 50.0%. Its empty minute window had zero counts and an unavailable rate. Tucking and reopening restored the selected lifetime view. This local preview was neither installed nor published.

## Resume here

The approved Reader controls and detachable-receipt stage is complete. After the user reported Information/Codex overflow in 0.15, a focused layout correction passed 12 native groups and independent review. **0.15.1/build33** is now open on 資訊 / Codex, with the existing Chrome launcher and LaunchServices pointing to `dist/information-layout-preview/Catecho.app`. The tabs/status fit the LCD and the channel caption fits the casing; Reader geometry, completed-flip admission and tear-off behavior are preserved. See [current stage status](READER-CONTROLS-STATUS.md) for patch evidence/artifacts and the completed [implementation plan](../superpowers/plans/2026-10-31-reader-dial-tear.md). Next action: user feedback. Do not repeat completed work or activation.

The approved radio receipt and integrated Reader are implemented and independently reviewed through `fb28042`. The **0.14.0/build31** app and verified `dist/Catecho-0.14.0-Reader-Receipt.zip` are ready for local testing; see [receipt-stage status](RECEIPT-STATUS.md) for source/review/build/hash evidence and the small remaining accessibility limitation. The [implementation plan](../superpowers/plans/2026-10-31-radio-reader-receipt.md) is complete. After delivery, the user explicitly requested activation: the old app quit gracefully, 0.14.0/build31 is open in Reader mode, and the existing Chrome launcher plus LaunchServices registration now point to this build. Next action: user tests the receipt and integrated Reader. Preserve completed prior stages.

The preceding translation stage delivered detailed right-click translation for selected Chrome articles and Preview PDFs. They approved the written design and implementation on 2026-10-31. Implementation and whole-stage review are complete; the 0.13.0/build30 app and 0.3.0 companion are active after the user approved activation. Chrome right-click and Preview Services translation, including cold launch, pass with generated text. See [translation-stage status](TRANSLATION-STATUS.md) for artifacts and evidence; await user feedback. The completed Questions stage below remains delivered; no user acceptance of Q&A is inferred from this new request.

The user reports PDF and EPUB books working and requests continuation. The original ordered sequence—text/browser capture, video/audio, local Save/Library, then native books—is complete. Book acceptance and delivery are in [BOOKS-STATUS.md](BOOKS-STATUS.md). The user approved the next increment, cited book questions, on 2026-10-30. Its implementation and whole-stage review are now complete; the 0.12.0/build29 preview is ready for user testing. See [question-stage status](QUESTIONS-STATUS.md) for artifacts, evidence and remaining scope.

The completed local library is recorded in [LIBRARY-STATUS.md](LIBRARY-STATUS.md); optional Karakeep connection remains deferred. Completed media and Chrome corrections through `af08d69` remain recorded in [MEDIA-STATUS.md](MEDIA-STATUS.md). Keep the working Books preview available while preparing the next stage.

First-stage implementation, component reviews and whole-branch review are complete. Reviewed native implementation: `c09e4e3`; browser packaging correction: `52e8a0f`. Automated checks passed. On 2026-10-27 the user reported “all tests done” after the manual setup/testing walkthrough, with no further errors reported. Record this as user-reported completion, distinct from independently observed results. No critical or important review findings remained at that handoff. Do not repeat completed first-stage setup or product discovery. Development preserved the original checkout and installed app.

## Canonical references

- [Root guidance](../../AGENTS.md), [native guidance](../../Sources/App/AGENTS.md), [browser guidance](../../BrowserExtension/AGENTS.md).
- [Design](../superpowers/specs/2026-10-26-context-reader.md), [implementation plan](../superpowers/plans/2026-10-26-context-reader.md).
- [User and developer setup](README.md), [browser installation](../../BrowserExtension/README.md).

## Implementation and review

| Component | State and commit evidence |
| --- | --- |
| Isolation and guidance | Complete; `16a47f1`, clean source at `f1082af`, separate feature worktree |
| Core contracts and Codex | Reviewed; `e7f0de7` + `0dad778`; process-group cleanup and custom CODEX_HOME fixes verified |
| Native capture and UI | Reviewed; `60f86b8` + `4c19bc7`; stale source after failed capture and repeated panel reveal fixed |
| Browser companion and inbox | Reviewed; `f80a64f` + `751e0a6`; excluded-descendant extraction and concurrent queue admission fixed, correction review approved |
| Local OCR | Synthetic English/Chinese, blank-image and local helper dispatch tests passed; `aea28bc` + `c09e4e3` |
| Shutdown correction | `c09e4e3`: retain cancelled work, close admission, await cleanup before AppKit exit, stop capture/OCR process groups; synthetic parent-exit regression passed |
| Whole-branch review | Approved at `c09e4e3`: spec and quality pass; P1 shutdown finding resolved; two minor boundaries recorded below |

## Verification evidence

The agent-run checks below used synthetic input. The agent did not read a real user screen, clipboard, document or browser profile to run them. User-operated testing is recorded separately below.

| Check | Result |
| --- | --- |
| `./test-reader.sh` | Passed: Unicode/input/reference validation; fake CLI success, errors, timeout, output bounds, cancellation and child-process cleanup |
| `./test-reader-native.sh` | Passed: cancellation, stale completion, retry, language, invalid capture, source reset, one-time queue reveal, retained cancelled work and closed shutdown admission |
| `./test-reader-shutdown.sh` | Passed with normal macOS process inspection: production shutdown contract, retired/active jobs, selector cancellation, stopped launchers/descendants, removed text/image directories after parent exit |
| `./test-reader-inbox.sh` | Passed: FIFO for distinct timestamps, consume once, malformed/oversized/stale input, symlinks |
| `./test-reader-ocr.sh` | Passed with normal macOS access: mixed English/Chinese text, local OCR helper and blank region; sandbox Vision initialization failed |
| Python browser-host/installer tests | 11 passed, including simultaneous admission at the 20-item bound and symlink-lock rejection |
| Node extension tests | 6 passed |
| `python3 BrowserExtension/tests/run_dom_tests.py` | 4 actual Chrome DOM cases passed: excluded descendants, bare page, nested blocks, selection priority; disposable profile |
| Existing `./test.sh` | Passed before and after feature changes; 318 PASS records |
| `./build.sh` | Passed at `c09e4e3`; ad-hoc signed build in `dist/Catecho.app`; strict/deep signature and ZIP integrity checks pass |
| Native preview | Idle/loading/result/error rendered with synthetic data and inspected; result image in `docs/images/reader-result.png` |
| Real Codex adapter | Passed with CLI 0.153.0 and a synthetic binary-search excerpt; English TLDR and two valid cited points |

The first live Codex attempt failed because the development sandbox prevented runtime database initialization. The same adapter passed with approved normal desktop access. Chrome and Vision fixture checks also required normal desktop access. This is separate from granting the app Accessibility or Screen Recording permissions.

## Local handoff

Source is preserved on `feat/context-reader`; development did not merge, push or replace the installed app. The user subsequently completed the manual setup walkthrough. The app is built from `c09e4e3`. The sibling output `Catecho-Context-Reader.zip` contains this app; SHA-256: `13211c892a9020ae9a2316662b2dff87a75cb17b045b774709f551d10e6943d4`. The browser companion and setup instructions remain in this source tree.

## User-operated acceptance — reported complete 2026-10-27

After the walkthrough and Chrome cache correction, the user reported “all tests done.” No further failure was reported. The walkthrough covered the following flows; completion is based on the user report, not independent observation or saved per-test results:

- Copied and Accessibility-selected text in the user's preferred apps; Command–Option–R focus behavior.
- Screen Recording permission, interactive rectangle selection, Escape cancellation and a real AppKit Quit gesture during capture/inference.
- Chrome extension registration, native messaging and cold app launch in the user's profile.
- English and Chinese summary output through the live provider; the separate agent-run live smoke test used English.

## Shutdown decision

A synthetic cancel-then-exit probe reproduced surviving Codex work and a retained text directory at `aea28bc`. The correction keeps cancelled/replaced tasks owned until completion and defers AppKit termination until cleanup finishes. Screen capture and local OCR run in owned process groups so cancellation can stop them independently; normal capture/OCR deadlines are 120/30 seconds. Cancellation polls every 20 ms, then uses a 100 ms TERM grace before KILL and reaping. Tests verify parent-exit cleanup; crashes, forced termination and power loss cannot run graceful shutdown.

## Boundaries and follow-up

The initial stage covered explicit text selection, clipboard, screen OCR and browser text. Audio/video ingestion, persistent libraries and text-bearing PDF/EPUB books were subsequently completed in the linked stages. Diagrams, book OCR and automatic hover inference remain deferred. Source IDs validate references, not factual entailment. Codex inference sends captured text to the provider; it is not offline.

The inbox sorts by file modification time; requests with exactly equal timestamps use filename order, so simultaneous captures have no strict admission-order guarantee. Captures expire on consumption after 24 hours; at most 20 can wait. The final review accepted this ordering limitation as nonblocking. Reader controls and menu entries currently remain in English even when Catecho uses Chinese UI; summary output-language controls are supported. UI localization is a documented follow-up.

## Browser loading follow-up — 2026-10-27

The user reported Chrome rejecting `__pycache__` while loading `BrowserExtension`. Earlier Python unit tests had generated caches in both the source root and its tests directory; Git ignored them, but Chrome still inspected them. The reported folder selection matched the original instructions.

Removed the generated caches. Added `package-browser-extension.py` to copy only the six browser runtime assets into `dist/ReadWithCatecho`; it never copies Python tools, tests or caches and refuses unrelated output contents without deleting them. Updated setup to load that generated folder and documented extension-ID re-registration when switching paths. Python test commands now use `PYTHONDONTWRITEBYTECODE=1` so subprocess imports also avoid caches.

Verification: the packaging check failed before the packager existed, then passed. Committed regression uses a synthetic source tree contaminated with root/nested caches and verifies exact runtime assets, manifest references, repeat packaging and preservation of unrelated output files. Python host/installer tests passed (11), Node tests passed (6), packaging regressions passed (2), and both source/generated extension directories contained no reserved-name entries after the tests. `git diff --check` passed. The user subsequently reported completing all manual tests after the reload instructions. The agent did not install an extension during this fix. The native app binary and ZIP are unchanged.
