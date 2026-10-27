# BiliNote reused subset

Source: https://github.com/JefferyHcool/BiliNote, revision `90940fde4d224d0f69ad99674f4af0a1ea52d3c4`, MIT. Original SHA-256 inventory: `vendor/original-sha256.json`; original notice: `vendor/LICENSE`.

File-level adaptations:

- `backend/app/downloaders/youtube_subtitle.py` → `vendor/youtube_subtitle.py`: retained track selection and transcript conversion flow; replaced app imports/configured proxy/logger with relative dataclasses and disabled library logging; injected optional API for testing; modern snippet attributes now preserve start/duration instead of stringifying objects. Anonymous requests session ignores environment/netrc.
- `backend/app/downloaders/bilibili_subtitle.py` → `vendor/bilibili_subtitle.py`: retained official public view/player API, CID selection, language preference and segment normalization; removed cookie/config reads and short-link resolution; relative dataclasses, canonical URL parsing, bounded 1 MiB API responses and anonymous session.
- `backend/app/models/transcriber_model.py` → `vendor/models.py`: retained upstream dataclasses unchanged.
- `backend/app/transcriber/whisper.py` → `vendor/whisper.py`: retained `WhisperTranscriber`, model/transcribe flow and segment/result conversion. Removed events/decorators/GPU detection/server model configuration, automatic download/cache deletion/retry and raw object retention. Explicit existing local model only, CPU int8, incremental transcript limits.
- `backend/app/downloaders/youtube_downloader.py` → `worker.py:Backend.download`: adapted only audio format, output-template, YoutubeDL context and extract_info flow. No server/cache/proxy/config abstractions; private fixed filename, no playlist, muted logger, metadata/progress size/duration limits, anonymous public access. Shared yt-dlp extraction also supports canonical Bilibili URLs.

The application/server, note generation, database, web UI, cookies and browser integrations are not included. `worker.py` is new bounded orchestration; it serializes only plain validated fields. The runtime and model are installed separately using explicit setup; FFmpeg is discovered, never installed by setup.

Runtime lock: `requirements.txt` includes all resolved transitive versions, installed and tested on CPython 3.12 / macOS ARM64. PyAV is deliberately pinned to 16.1.0: the otherwise resolver-selected 19.0.2 removed the `metadata_errors` argument needed by faster-whisper 1.2.1. Model: `Systran/faster-whisper-base` revision `ebe41f70d5b6dfa9166e2c581c45c9c0cfc57b66`; setup downloads only config/model/tokenizer/vocabulary files and marks readiness after a local-only load.

Additional adaptations: YouTube transport has a 15-second per-request timeout and 8 MiB response cap (video HTML may exceed transcript size); Bilibili response cap is 1 MiB. Worker validates transcript count/timestamps/UTF-8 size before serialization. Both Python logging and native library stdout/stderr are suppressed inside read jobs. The Swift adapter remains responsible for the hard process-group deadline/cancellation/cleanup, including native inference that does not return to the Python signal handler promptly.

Review hardening: bounded YouTube transport now overrides `Session.request` so Innertube POST and GET both enforce timeout/response cap and close responses even on exceptions. Bilibili transport closes response/session in `finally`. An explicit unavailable multipart page raises a typed error mapped to `invalid_input`; it never substitutes first-part captions or falls through to download.
