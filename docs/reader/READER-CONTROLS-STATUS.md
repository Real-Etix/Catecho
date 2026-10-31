# Reader controls and detachable receipts status

Updated 2026-11-01 (Asia/Shanghai). Base `267cae7`; branch `feat/radio-reader-receipt`.

User approved the third generated image and added that receipt reveal must wait for the completed return flip. [Approved design](../superpowers/specs/2026-10-31-reader-dial-tear-design.md), [implementation plan](../superpowers/plans/2026-10-31-reader-dial-tear.md).

Implementation, root acceptance and independent whole-stage review are complete. Review of `267cae7..8ca5c3c` found no Critical, Important or Minor issues. The **0.15.1/build33** layout correction below is now active following the user's Information-mode bug report. Development preserved the running 0.14 app until the original activation request. No new setup permissions are needed for these presentation changes.

## Information layout correction — 2026-11-01

The user's screenshot exposed Codex content overflowing the shared 252-point LCD: navigation touched the top and the status crossed the bottom. A generated native regression reproduced navigation at y=56 and status ending at y=309 for an LCD spanning y=54…306. The integrated navigation row had not been included in Codex's vertical space budget.

The correction reduces chart height and blank spacing in the integrated Codex panel and its time selector, preserving font sizes, numeric logic and controls. The standalone Codex/default settings pickers retain their defaults. Feed's dial regains its intrinsic horizontal width; the wider caption remains Reader-only. Shared casing/LCD size, paper outlet, Reader layout and flip/tear behavior are unchanged. Simply restoring the taller display was rejected because it displaced the channel caption into the outlet.

`./test-radio-receipt-preview.sh` passed **12 groups**, including the new real-render bounds check, actual flip completion, joined paper movement, detached transient results, citation focus and desktop lifecycle. Classic/Flat English navigation is now at y=69/68, status ends at y=297, and the caption ends at y=383 above the outlet. The assertion requires at least eight points of bottom space; the original y=309 failure remains rejected. Eight generated Information frames cover both materials and three languages, plus news and standalone Codex. Root inspected Traditional/Simplified Chinese, news and standalone renders. Bounds assertions exercise populated English hourly data; empty/unavailable states and other display scaling were not independently added to this regression. Existing general-suite results above are historical, not rerun for this UI-only correction.

Focused independent review found no Critical, Important or Minor findings. Logs/review are retained under `.superpowers/sdd/information-layout-*`. Durable native guidance now requires checking Information/Codex when changing the shared radio.

- Active app: `dist/information-layout-preview/Catecho.app` — **0.15.1/build33**.
- ZIP: `dist/Catecho-0.15.1-Information-Layout.zip`; SHA-256 `4ae69223cc59978b8c4df686b0d64bb16ec70e6bec5d2f85be821b9bc912e0e9`.
- Production build passed; all 187 frozen inputs, 17 packaged resources, 25 upstream hashes and 10 browser assets match. Strict signature and ZIP integrity passed; all 20 archived bundle files match byte for byte.

Applied the correction to the running app under the user's fix/activation request. Its Quit shortcut did not exit; normal macOS application termination succeeded, with old-process exit confirmed before opening 0.15.1. Only the patched app is running, left on 資訊 / Codex. Visible inspection confirmed the requested panel's tabs, status and channel caption fit their surfaces. No new capture or inference was started. Existing Chrome launcher and LaunchServices now target this exact build, with a private rollback copy and unchanged permissions. Await user feedback.

## Implementation evidence

| Scope | Commit and result |
| --- | --- |
| Staged dial/previous/next and inset language controls; completed-front admission | `87e7e3a` + `79e13a4`. Behavioral RED reproduced early print consumption and unstaged incoming book/translation language routing; final radio suite passed 11 groups. Scoped re-review approved. |
| Shared ivory underside and physically descending paper/tools | `40154a4`. Receipt/radio/native preview suites passed 5/11/9 groups. Native early/rest frames inspected; OCR verified the Expand label moves with the surface rather than merely being uncovered. Scoped review approved. |
| Snapshot-owned detachable slips, suppression, close/shutdown and real mounted flip | `b0d376d` + detached torn-top polish `0c95d76`. Historical-source and restore/re-detach regressions reproduced before correction. Detached/radio/workspace/native preview suites passed 4/11/3/11 groups; the final duplicate-suppression correction received a focused 4-group rerun. Scoped review approved. |
| Final build and general regressions | `./build.sh dist/reader-controls-preview` passed. The interrupted general run completed 131 PASS checks through DiscoveryModel; a continuation of the unchanged `test.sh` from Webpage through CodexLifetime exited zero with 187 more, totaling 318. No logged failures or compiler warnings. |

Reports/logs are retained locally under `.superpowers/sdd/reader-controls-*`; historical task evidence is not substituted for the checks described here.

The final whole-stage report is `.superpowers/sdd/reader-controls-final-review.md`. It reviewed the integrated timing, source routing, casing/feed and detached ownership against the approved design and execution records. No further code changes or duplicate test runs were required. The subsequent completion commit updates only status/plan documentation.

## Native acceptance

The final production binary rendered 21 generated radio scenarios plus expanded views and composition, retained under `dist/reader-controls-preview/renders`. Coverage includes Classic/Flat, English/Simplified/Traditional UI, book/question/translation, incomplete coverage, compact/display-only layouts and physical mid-feed geometry. Root inspected representative frames and the final detached torn-top rendering.

The native mounted flip test recorded `frontReady=false`, pending print retained, and paper/actions absent at the early return frame; actual SwiftUI completion then admitted the print once and displayed paper/actions. Stale completions, remount invalidation and Reduce Motion are covered by deterministic tests. This is distinct from merely rendering a still frame or manually marking the face complete.

A separately signed fixture with unique bundle identity, memory libraries and generated providers exercised the final app without touching the real session. Native GUI checks confirmed source and language staging leave the existing receipt unchanged; a 15-point corner pull keeps it attached; a 50-point downward pull from the exposed corner beneath the full casing detaches it; its citation opens the exact generated source; and Close leaves the radio without reprinting. The final torn top and integrated tool strip were inspected. An initial automation coordinate error was retried successfully. A detached drag was issued through the GUI, but screen-position change was not independently measured there; mounted native tests establish window movement, unchanged radio anchor and synthetic multi-screen clamping. Physical cross-monitor traversal and VoiceOver remain untested. Old-slip Copy/Save/Expand after a newer result, duplicate restore, no implicit persistence and shutdown are covered by focused native tests.

The fixture quit through its own menu. Process inspection confirmed it was gone and the existing 0.14 process remained open. No live AI provider, real source capture, OS permission flow or Chrome/Preview delivery was exercised in this presentation stage.

## Original 0.15.0 delivery artifacts

- App: `dist/reader-controls-preview/Catecho.app` — **0.15.0/build32**.
- ZIP: `dist/Catecho-0.15.0-Reader-Controls.zip`.
- SHA-256: `0793fd170b286d44c82b150a6329aae1989e6dc1756b0db7f02263217ef98fd0`.
- All 187 recorded build/source/resource/browser inputs match the built revision. Strict signature verification passed; version, executable, production identity and Service metadata match. Production contains no synthetic-preview marker.
- All 17 packaged resource comparisons, 25 vendored ZIPFoundation hashes and 10 unchanged Chrome assets match. ZIP integrity passed and all 20 app-bundle files match byte for byte.

Keep the feature branch/worktree. Await user testing; do not repeat completed implementation or activation.

## Activation for user testing — 2026-11-01

At the user's explicit request, the old 0.14 app quit through its own Quit menu, and process inspection confirmed it exited before the reviewed `dist/reader-controls-preview/Catecho.app` opened. Confirmed 0.15.0/build32 metadata, strict signature and matching 187 build inputs. Only the updated app process was running. Revealed the radio and selected 閱讀 (Reader); the new source dial/previous/next, inset language choices and explicit 閱讀 action are available. No capture or inference was started.

Updated only the existing Chrome native launcher's app target from receipt-preview to reader-controls-preview, preserving a private rollback copy. Installed host code still matches source. Refreshed LaunchServices registration for the exact new app path. The extension, allowed origin and browser permissions were not changed; no Applications replacement or live Chrome/Preview capture was performed. Receipt timing and tear-off behavior now await user testing in the active build.
