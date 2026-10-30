# Read with Catecho — Chrome companion

This companion sends an explicitly selected passage or readable page text to Catecho. The translation-enabled companion adds a selection-only **Translate & Explain with Catecho** command. Both the updated extension and native host are required; [detailed translation setup](../docs/reader/TRANSLATION.md) and [stage verification](../docs/reader/TRANSLATION-STATUS.md) describe the current build. The existing companion also supports a Chrome caption fallback for YouTube/Bilibili links you submit inside Catecho. It keeps browser cookies in Chrome and does not monitor browsing, record browser audio, read video frames or bypass paywalls. See the [Chrome video setup and acceptance guide](../docs/reader/CHROME-VIDEO.md); current verification is recorded in [media status](../docs/reader/MEDIA-STATUS.md).

## Set up

Requires the Catecho build containing Context Reader, Chrome, Python 3, and a signed-in Codex CLI. Safari is not supported by this extension package.

1. Build Catecho from the repository root with `./build.sh`. Keep the resulting `dist/Catecho.app` at a stable location. Quit another running copy of Catecho before opening this build; both share the existing app identity.
2. Run `python3 -B package-browser-extension.py` from the repository root. Open `chrome://extensions`, enable Developer mode, choose **Load unpacked**, and select the generated `dist/ReadWithCatecho` directory. It contains only browser runtime files; the source directory also contains Python tools/tests, whose caches Chrome rejects.
3. Copy the extension's 32-letter ID from its card.
4. From the repository root, explicitly register the native host:

   ```sh
   python3 BrowserExtension/install_native_host.py \
     --extension-id YOUR_EXTENSION_ID \
     --app '/absolute/path/to/Catecho.app'
   ```

5. Reload the extension. On an ordinary HTTP/S webpage, click **Read with Catecho → Summarize this page**. Selected text takes priority. The context menu offers page and selection actions; the default browser shortcut is **Option–Shift–R**. You can change it at `chrome://extensions/shortcuts`.

If switching from a previously loaded source folder to the generated folder, remove the old extension entry and register the ID shown for the generated folder. Keep the generated folder at a stable path. Rerun the packaging command after changing browser assets, then reload the extension.

The installer registers only that extension ID and writes it into Catecho’s private `native-host/browser.json` for app-initiated video jobs. It copies its host into `~/Library/Application Support/CatechoReader/native-host` and creates `com.catecho.reader.json` in Chrome's per-user `NativeMessagingHosts` directory. It does not enable an extension or change any other browser setting. Rerun it if the app, Python installation or extension ID changes.

## Detailed selection translation

Select text on an HTTP/S article and choose **Translate & Explain with Catecho** from the right-click menu. The command sends exactly the event selection, without reading the whole page or running a page script. Its limit is 12,000 UTF-8 bytes and 128 KiB per request envelope. Text whitespace is preserved apart from line-ending normalization. The current source page title and usable HTTP/S URL accompany the selection.

Catecho uses its existing Codex backend for full translation and explanations in a separate panel. If another reading job is active, the request waits visibly. Source selection itself never triggers inference. Chrome PDF-viewer compatibility is not part of this initial target; Preview PDFs use the separate macOS Service.

After updating, reload the browser-only package and rerun the native-host installer for the same extension ID and the translation-enabled app path. An older host/app rejects the new typed request instead of treating it as a summary.

## Video-link fallback

After reloading the updated extension and rerunning its native-host installer, paste a video link in Catecho normally. If the public reader reports an access rejection, Catecho opens a temporary Chrome job. The first job for a provider asks you to enable access for that provider; later jobs run without an extension click. Only the submitted video is read. Denied access, missing captions and site verification are reported as errors. If Chrome asks you to sign in or verify, complete that yourself and retry.

Job files are private and temporary, with a 180-second expiry. Cancel and Quit request browser cleanup; a tab you navigate away from the submitted video is left alone. This path returns captions, not audio recordings. The direct public media worker still tries local speech transcription when available.

## What happens to the content

The extension extracts rendered article/main text, skipping navigation, hidden blocks and duplicate nested passages. This is a heuristic, not a promise of full-document extraction. Some web apps, frames, protected pages, PDF viewers and media pages need selected-text or clipboard capture instead.

The native host writes a private, bounded request file into `~/Library/Application Support/CatechoReader/inbox` and opens Catecho. Catecho removes each file as it consumes it. Requests older than 24 hours are discarded on consumption. Up to 20 summary and translation handoffs combined can wait; a full queue asks you to finish items first. Captures contain at most 80,000 UTF-8 bytes of text and 256 KiB of JSON. Longer material is rejected so it is not silently summarized from a truncated source.

Catecho displays a queue count and **Next capture** when you already have a result, preserving it until you choose the next request. The separate translation lane dispatches only explicit translation requests and does not consume a summary waiting for Next capture. Selected text is sent to Codex for the action you requested: summarization or detailed translation. The native host cannot access Codex credentials.

## Troubleshooting

- **Cannot load extension / `__pycache__`:** use the generated `dist/ReadWithCatecho` folder instead of the source directory. The packager excludes Python code, tests and caches.
- **Not connected:** check the extension ID and app path, run the installer, then reload the extension.
- **Page cannot be read:** select a passage, or copy it and use Catecho's **Read Clipboard** action.
- **Page too long:** select a smaller excerpt; there is no silent truncation.
- **Sent but not summarized:** open Catecho Reader and choose **Next capture**; check the displayed Codex error if a request failed.
- **Codex unavailable:** install/sign in to the Codex CLI. This initial adapter uses the existing CLI account and does not copy authentication or import provider configuration.

## Remove the connection

Remove the extension in Chrome. Remove its `com.catecho.reader.json` file from Chrome's `NativeMessagingHosts` directory and the `CatechoReader/native-host` directory if you no longer use the connection. Pending captures are in the separate `CatechoReader/inbox` directory; remove them if you want to discard the queue. Do not delete other native-host registrations.

## Tests

```sh
python3 -B Tests/BrowserPackage/main.py
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s BrowserExtension/tests -p 'test_*.py'
node --test BrowserExtension/tests/*.test.mjs
python3 BrowserExtension/tests/run_dom_tests.py
./test-reader-inbox.sh
```

Tests use temporary directories and synthetic text. They do not install into the user's browser. Actual extension installation and app launch acceptance are distinct from these tests.

The DOM runner requires Chrome (set `CHROME_BIN` for another binary location). It runs the committed synthetic fixture headlessly in a fresh temporary profile and deletes that profile afterward. It verifies excluded descendants, bare-page filtering, nested-block deduplication and explicit selection priority. It needs permission to launch Chrome when the development sandbox blocks desktop processes.
