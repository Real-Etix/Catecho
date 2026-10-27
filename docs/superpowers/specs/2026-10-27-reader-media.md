# Catecho media reader design

## Authorization and sequence

The first reader milestone and manual walkthrough are complete. The user now says “go ahead with your implementation plan.” The earlier design explicitly placed BiliNote video processing after native/browser text capture, followed by Karakeep storage and Open Notebook book research. This stage implements that video/audio workflow in Catecho; it does not rebuild the completed first stage or introduce a separate dashboard. Scope follows the previously proposed path: submit media, extract timestamped text, summarize through Codex, display in the same reader.

Base: `bb5bd74`; reuse the current isolated worktree on `feat/reader-media`. Preserve the previously tested app bundle while validating the new build in `dist/media-preview`.

## Experience

Add explicit **Video link** and **Audio/video file** actions to the native reader. A link form accepts canonical YouTube (including shorts/youtu.be) and Bilibili video URLs. A file chooser accepts local audio/video. Existing selection, clipboard, screen and browser controls remain compatible. Show transcript preparation separately from summarization; Cancel and Quit stop owned jobs and clean temporary media. After preparation, Codex produces the existing cited bilingual summary. Source passages show timestamps; supported web-video timestamps open the original video at that point. Local file timestamps are shown as text, without promising seeking in an external player.

Try platform captions first; if unavailable, download audio and transcribe locally. Local files go directly through local transcription. Explain caption/transcription provenance and that visual-only information is not included. No silent truncation. Existing 80,000-byte summary input limit remains; oversized transcripts report a shorter-media suggestion.

## Reuse and architecture

BiliNote pinned source: https://github.com/JefferyHcool/BiliNote at `90940fde4d224d0f69ad99674f4af0a1ea52d3c4` (MIT). Its main `/generate_note` API requires an AI provider and runs its own note pipeline. Reuse its downloader, subtitle and Whisper modules in a narrow local Python worker instead. Keep the MIT notice, upstream revision, original file hashes and a file-level adaptation list. Do not claim wholesale unmodified reuse. A known compatibility adaptation is modern youtube-transcript-api snippet attributes, which upstream currently treats as strings with timestamp zero.

The worker returns a bounded JSON transcript; Swift validates it and turns timestamped segments into numbered source passages. Codex remains the only summarization backend. Worker scripts and vendored sources ship as app resources. A separate, explicitly run setup script provisions a private per-user Python virtual environment and multilingual base Whisper model at `~/Library/Application Support/CatechoReader/MediaRuntime`. FFmpeg is required and is already available on this development Mac. Test installations can override the runtime directory. Do not install the entire BiliNote UI/server, start an HTTP listener or read an existing BiliNote database.

Worker contract: `python -B worker.py --request REQUEST.json --output TRANSCRIPT.json --runtime RUNTIME_DIR`. Request JSON is `{schemaVersion:1,kind:"url"|"file",value:String}`. Success JSON is `{schemaVersion:1,title:String,sourceURL:String|null,language:String|null,method:"captions"|"whisper",segments:[{start:Double,end:Double,text:String}]}`. Private job working directory is owned and removed by the Swift adapter. Failures use nonzero exit and a short actionable error; never log source text, credentials or raw upstream diagnostics. No Codex call occurs in the worker.

## Global constraints

- Apple Silicon, macOS 14+; preserve existing radio behavior, bundle identity and prior capture APIs.
- Explicit user actions only. No passive capture, browser cookie/profile import or background processing of new content.
- Only canonical HTTPS YouTube/Bilibili video URLs and explicitly selected local media are accepted. Other sites, playlists and indirect short-link domains are rejected with guidance.
- Request maximum 16 KiB; transcript JSON maximum 1 MiB; extracted text maximum 80,000 UTF-8 bytes; maximum 20,000 segments; maximum duration 7,200 seconds; local/downloaded media maximum 512 MiB. Reject invalid/over-limit input, never silently truncate.
- Media job timeout 900 seconds. Owned process groups must be cancelled, terminated and reaped before cleanup and app exit; retain cancelled/replaced jobs until cleanup completes.
- ASR runs locally using a preinstalled model. Do not download a model silently during an ordinary read action. Only transcript text reaches Codex.
- Tests use synthetic input and temporary state. No real screen, browser profile, private media, OS permission grant, installation over the existing app or public publishing.
- All reused source has pinned provenance and retained license notices. Python code/tests/caches stay outside the loadable Chrome extension package.

## Evidence

Tests cover URL/file validation, caption preference, caption object timestamps, ASR fallback, bad/oversized transcript output, deterministic source mapping/timestamp links, cancellation/timeout/descendants, retired jobs and model transitions. Run a real local ASR check on synthesized speech, a worker smoke using installed dependencies, and a synthetic provider/model integration. Validate native media states visually without touching user input. Report live external-site success only if actually tested; access restrictions remain visible errors with local-file fallback. Existing reader suites and build must pass. Do not infer that media contains diagrams from its transcript.

## Later stages

Karakeep saved library, Open Notebook full-book research, TikTok/Douyin direct links, frame/image analysis, automatic hover inference and long-document hierarchical summarization are separate follow-ups.
