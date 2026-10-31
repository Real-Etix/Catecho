# Reader controls and detachable receipts status

Updated 2026-10-31 (Asia/Shanghai). Base `267cae7`; branch `feat/radio-reader-receipt`.

User approved the third generated image and added that receipt reveal must wait for the completed return flip. [Approved design](../superpowers/specs/2026-10-31-reader-dial-tear-design.md), [implementation plan](../superpowers/plans/2026-10-31-reader-dial-tear.md).

Implementation is starting. Tasks: staged hardware controls/flip completion, fixed underside and joined paper actions, detachable snapshot-owned slips, then native acceptance/review/isolated build. Current 0.14 app and Chrome/Service registration stay unchanged. No new setup permissions are needed for these presentation changes.

Task reports and test evidence will be recorded here when complete. Proposed handoff: 0.15.0/build32 under `dist/reader-controls-preview`.
