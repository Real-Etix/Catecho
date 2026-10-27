# Read submitted video links through Chrome

This is the setup and acceptance guide for the Chrome fallback under development. Check [MEDIA-STATUS.md](MEDIA-STATUS.md) for which build and live cases are verified.

Paste a YouTube or Bilibili link into Catecho's **Context Reader → Video link** dialog. Catecho first tries its public transcript/audio reader. If the site rejects that connection, the Chrome companion can open the submitted video in your normal browser session and return its available captions. You do not need to click the extension for each video.

Chrome access does not guarantee captions. If a site requests sign-in or verification, complete it yourself in Chrome and retry the link. Catecho does not solve verification, copy cookies, or inspect browser profiles. This fallback reads the video's captions, not visual frames or browser audio. Videos without accessible captions may still need a local audio/video file; the existing public audio transcription path is tried before Chrome.

## One-time setup

1. Keep the updated Catecho preview app at a stable path and quit older copies.
2. For the packaged companion, run `python3 -B package-browser-extension.py` and keep its existing folder stable. If your current extension is still loaded from `BrowserExtension`, reload that same entry for this update; do not switch folders or IDs mid-test. Run Python tools with `-B` and tests with `PYTHONDONTWRITEBYTECODE=1` so Chrome never sees `__pycache__`. The clean `dist/ReadWithCatecho` folder is recommended for a later explicit migration, which requires re-registering its new ID.
3. In `chrome://extensions`, reload **Read with Catecho**. Its updated version is 0.2.0.
4. Rerun `BrowserExtension/install_native_host.py` with the existing extension ID and the updated app path, as shown in the [companion guide](../../BrowserExtension/README.md). The installer now also records the ID in Catecho's own private configuration.
5. On the first fallback for a provider, the Chrome job page offers an **Enable** button. Grant the listed site access if you want automatic video reading. YouTube and Bilibili access are separate; unrelated sites are not requested.

There is no macOS Accessibility, Screen Recording or Automation permission required by this Chrome transcript path. Other Catecho capture features have their own permissions.

## Manual acceptance

Use these as separate checks; a successful build or fixture test does not complete them.

- **YouTube:** submit `https://www.youtube.com/watch?v=XSfmOH_xVSU`. Observe the Chrome job and then Catecho. A successful result must identify this lecture, say captions, include timestamped source passages and offer a TLDR. The title/description alone is not a successful transcript.
- **Bilibili:** submit a normally playable BV video, such as `https://www.bilibili.com/zh-Hant/video/BV1BM411G7TU`. If the direct public reader succeeds, this checks that path only. A separate Chrome-only acceptance probe is needed to exercise the fallback; do not manufacture a production error to force it.
- **Language:** try English and Simplified Chinese output. The source passages should remain faithful to the caption language and timestamps.
- **Cancel:** cancel while Chrome is preparing the video. Catecho must stop; only the temporary job's video may close. Previously open tabs must remain.
- **Quit:** quit Catecho while a job is running, then reopen. There must be no late summary or old job resumed automatically.
- **Navigation:** navigate the temporary video tab to a different page. Catecho must reject the changed source and leave that new page alone.
- **Denied permission / no captions:** expect an explicit message. Do not accept a description summary as a substitute.

## Data and cleanup

One private job directory under `~/Library/Application Support/CatechoReader/BrowserJobs` contains the requested video URL and temporary result. The native host and app validate versions, timestamps, source identity, full video duration and size limits independently. Jobs expire after 180 seconds. Normal completion/cancellation removes the directory after browser cleanup acknowledgement, with a bounded wait. Forced process termination, browser crashes and power loss cannot guarantee graceful cleanup; expired requests cannot be resumed as fresh jobs.

Only user-created jobs may trigger extraction. Optional host permissions let the extension read the requested providers, but the code does not monitor other tabs, scrape browser history, or start reads on hover. Browser content is untrusted data; it never becomes a shell command or an instruction to the summarizer.
