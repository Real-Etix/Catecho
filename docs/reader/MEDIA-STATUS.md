# Media reader status

Base `bb5bd74` · branch `feat/reader-media` · started 2026-10-27 (Asia/Shanghai).

The user authorized continuation of the original implementation sequence after completing the first-stage manual tests. Next stage is BiliNote video/audio extraction → existing Codex adapter → Catecho timestamped TLDR. See [design](../superpowers/specs/2026-10-27-reader-media.md) and [plan](../superpowers/plans/2026-10-27-reader-media.md).

- Research complete: upstream `90940fde4d224d0f69ad99674f4af0a1ea52d3c4`, MIT. Main API includes upstream LLM generation, so use a narrow pinned downloader/transcriber subset. Known snippet-object timestamp compatibility fix required.
- Task 1 worker/setup/provenance: pending.
- Task 2 Swift contract/process adapter: pending.
- Task 3 native integration/verification: pending.
- Existing working app and browser setup stay available. New build target is `dist/media-preview`.
- No media processing or new runtime installation has been performed yet. All verification must distinguish fixtures, generated-speech ASR and live external-site results.
