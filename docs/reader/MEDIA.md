# Video and audio TLDR

The media reader adds two explicit actions to Context Reader: **Video link** for YouTube and Bilibili, and **Audio/video file** for a file on your Mac. Captions are preferred. When captions are unavailable, Catecho downloads the accessible audio and transcribes speech locally, then sends the transcript text to Codex for a TLDR.

![Synthetic media reader result](../images/reader-media-result.png)

## Use the preview

1. Quit the running Catecho using its menu or the radio's Quit control.
2. Open `dist/paste-preview/Catecho.app` from this project, or extract the sibling `Catecho-Video-Reader.zip`. This includes the direct-link fixes and the Command–V correction. Existing local runtime setup can be reused.
3. Open Context Reader. Choose **Video link**, paste a full HTTPS YouTube or Bilibili BV link with **Command–V (⌘V)**, then submit; or choose **Audio/video file** and select a file.
4. During **Preparing transcript…**, Cancel stops extraction/transcription. Catecho then summarizes the transcript with the selected output language.
5. Check the numbered source passages. Web-video timestamps link to the corresponding time; Bilibili links preserve the requested part. Local-file timestamps identify positions but do not launch a player.

YouTube watch links, Shorts and `youtu.be` links are supported. Bilibili accepts full `/video/BV…` and `/zh-Hant/video/BV…` links; a `p` query selects a part. Paste the expanded link when a share sheet gives `b23.tv`. Playlists and other platforms are outside this stage. You can choose an audio/video file you can access instead.

The direct-link correction was verified with a YouTube caption-based TLDR and an 8:46 Bilibili lecture transcribed locally into 18 timestamped passages before Codex summarization. Everything starts from the pasted link inside Catecho. No Chrome extension click, browser-cookie import or new macOS permission is needed. Audio transcription takes longer than reading available captions.

A summary covers captions or transcribed speech. It does not interpret video frames, slides, diagrams or silent visual content. Local speech recognition can make mistakes, especially with names, formulas, music and overlapping voices. Check the source before relying on a detail.

## One-time local setup

Requirements: Apple Silicon, macOS 14+, Python 3.12, FFmpeg with `ffprobe`, Node.js 22 or newer for YouTube extraction, and the existing signed-in Codex CLI. The tested Python location is `/opt/homebrew/opt/python@3.12/libexec/bin/python3`. Setup discovers FFmpeg and Node.js on PATH. If Python is elsewhere, set `PYTHON` to its executable when running setup. Use `--node /absolute/path/to/node` if Node is not on PATH.

Run from the Catecho project:

```sh
./setup-reader-media.sh
```

Setup installs pinned Python dependencies and a pinned multilingual `base` speech model under:

```text
~/Library/Application Support/CatechoReader/MediaRuntime
```

It writes readiness configuration only after loading the model successfully. Internet access is needed for this initial setup and for web media; ordinary file transcription uses the preinstalled local model. A missing model produces setup guidance instead of starting a download. Codex summarization still requires provider access and uses your account limits.

For an isolated developer runtime:

```sh
./setup-reader-media.sh --runtime "$PWD/.build-local/media-runtime"
```

Do not move a provisioned virtual environment; rerun setup at its intended destination. The app uses the fixed Application Support location. The app ZIP includes the worker, license and setup script, but not the Python runtime/model; another Mac needs its own setup. If the app reports missing setup, copy its displayed Terminal command: it points to the setup script inside that app bundle.

## Access, limits and data

- Public site access depends on the publisher. A video may require sign-in, subscriptions, region access, or may block automated requests. Catecho does not import browser cookies or bypass access restrictions.
- For accessible Bilibili pages, Catecho can use public page metadata and a temporary anonymous session issued by Bilibili when the separate subtitle API is unavailable. It verifies the requested part and duration and rejects identified previews. The session remains in memory and is discarded after use.
- Limits are two hours per item, 512 MiB of media, 80,000 UTF-8 bytes of transcript text including rendered timestamps, and 15 minutes of preparation time. Longer material is rejected; choose a shorter clip.
- Only an explicit submission starts processing. Opening or cancelling an input form does not read media. There is no passive hover processing.
- Media and transcript working files live in a private temporary job directory and are removed after success, failure or cancellation. Runtime dependencies and the model remain installed for reuse. Force Quit, crashes or power loss cannot run normal cleanup.
- Only the transcript goes to Codex; original audio/video is not uploaded to Codex. Results remain in memory unless you explicitly save them in a library-enabled build. [Saved readings](LIBRARY.md) retain text and timestamps, not original media. Full-book research remains a later stage.
- This stage reuses a narrow MIT-licensed BiliNote subset. See [exact upstream revision, original hashes and adaptations](../../ReaderMedia/UPSTREAM.md).

## Verification

[MEDIA-STATUS.md](MEDIA-STATUS.md) records completed checks and distinguishes deterministic fixtures, generated-speech local transcription, live Codex summarization and external-site access. The first-stage macOS/Chrome permission checks remain recorded in [STATUS.md](STATUS.md).

Useful focused commands:

```sh
PYTHON="$HOME/Library/Application Support/CatechoReader/MediaRuntime/venv/bin/python3" ./test-reader-media-worker.sh
./test-reader-media.sh
./test-reader-native.sh
./test-reader-media-input.sh # Native synthetic dialog; requires normal desktop event dispatch
./test-reader-shutdown.sh
./build.sh dist/paste-preview
```

For manual media acceptance, try one short accessible video and one short local recording, switch English/Chinese output, follow a timestamp, cancel during preparation, and quit while preparing. These are new media flows; completing the earlier text/browser permission tests does not validate them automatically.

## Chrome fallback for rejected video links

The new Chrome-assisted path is described in [CHROME-VIDEO.md](CHROME-VIDEO.md), with build/live verification in [MEDIA-STATUS.md](MEDIA-STATUS.md). It keeps the paste-link workflow and uses available captions in your browser session. It requires the updated companion and native-host registration, plus optional provider access approved once in Chrome. Cookies remain in Chrome. Site verification and unavailable captions can still prevent a summary.
