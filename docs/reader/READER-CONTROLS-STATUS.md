# Reader controls and detachable receipts status

Updated 2026-11-01 (Asia/Shanghai). Base `267cae7`; branch `feat/radio-reader-receipt`.

User approved the third generated image and added that receipt reveal must wait for the completed return flip. [Approved design](../superpowers/specs/2026-10-31-reader-dial-tear-design.md), [implementation plan](../superpowers/plans/2026-10-31-reader-dial-tear.md).

Implementation, root acceptance and independent whole-stage review are complete. Review of `267cae7..8ca5c3c` found no Critical, Important or Minor issues. The **0.15.0/build32** app is active after the user's requested switch on 2026-11-01; the render matrix and verified ZIP remain available. Development preserved the running 0.14 app until that request. No new setup permissions are needed for these presentation changes.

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

## Artifacts

- App: `dist/reader-controls-preview/Catecho.app` — **0.15.0/build32**.
- ZIP: `dist/Catecho-0.15.0-Reader-Controls.zip`.
- SHA-256: `0793fd170b286d44c82b150a6329aae1989e6dc1756b0db7f02263217ef98fd0`.
- All 187 recorded build/source/resource/browser inputs match the built revision. Strict signature verification passed; version, executable, production identity and Service metadata match. Production contains no synthetic-preview marker.
- All 17 packaged resource comparisons, 25 vendored ZIPFoundation hashes and 10 unchanged Chrome assets match. ZIP integrity passed and all 20 app-bundle files match byte for byte.

Keep the feature branch/worktree. Await user testing; do not repeat completed implementation or activation.

## Activation for user testing — 2026-11-01

At the user's explicit request, the old 0.14 app quit through its own Quit menu, and process inspection confirmed it exited before the reviewed `dist/reader-controls-preview/Catecho.app` opened. Confirmed 0.15.0/build32 metadata, strict signature and matching 187 build inputs. Only the updated app process was running. Revealed the radio and selected 閱讀 (Reader); the new source dial/previous/next, inset language choices and explicit 閱讀 action are available. No capture or inference was started.

Updated only the existing Chrome native launcher's app target from receipt-preview to reader-controls-preview, preserving a private rollback copy. Installed host code still matches source. Refreshed LaunchServices registration for the exact new app path. The extension, allowed origin and browser permissions were not changed; no Applications replacement or live Chrome/Preview capture was performed. Receipt timing and tear-off behavior now await user testing in the active build.
