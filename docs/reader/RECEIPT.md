# Reading with the radio and receipt

The reviewed Reader build, 0.15.1/build33, includes source controls, detachable receipts and the corrected Information/Codex spacing. [Current stage status](READER-CONTROLS-STATUS.md) records completed verification and local artifacts; the preceding [0.14 status](RECEIPT-STATUS.md) retains its delivery evidence.

## Choose what to read

Switch the radio display from Feed to Reader. Click the tuning dial or previous/next buttons to choose selected text, copied text, a screen area, a video link, a local audio/video file, a PDF/EPUB book, or clipboard translation. Choosing a source only stages it; press Read, Translate or Choose scope to proceed. The inset language buttons stage the output language. Feed mode keeps its existing station/story controls. Chrome's existing Read/Translate context menus and Preview's translation Service use the same Reader.

Each source keeps its existing access limits. A screen area covers the captured region; selected text covers the selection; video summaries use available captions or transcribed speech. The receipt does not imply access to a full article, an entire book or the visual frames of a video.

Choosing a language stages the next request. The result already on paper continues to show the language in which it was produced. Start Read, Translate, Summarize or Ask explicitly when ready.

## Read the receipt

The short receipt prints the takeaway and its source or book coverage. Copy includes the complete result, even if the paper preview ends after a few lines. Expand opens the full reading view with original source references.

Save is available for ordinary reading and book summaries. Translation and book answers stay in the current session. Saving is always explicit. A source reference opens its original passage in the expanded Reader.

While new work runs, the previous receipt remains available and is labelled as the previous result. A partial book result shows its incomplete coverage. Cancel and Retry remain available in the operation view.

The paper feeds once for a new result, over 1.8 seconds. It stays hidden while the radio flips. Returning from settings reveals an existing receipt only when the front has settled, without printing it again; a new result received on the back waits for that point before feeding. Reduce Motion shows it immediately. On a short screen, the receipt becomes compact or the radio offers Open result instead.

The ivory underside exit stays part of the casing in every mode. The slim Copy / Save / Expand strip belongs to the paper and moves with it.

## Tear and move a receipt

Pull the top-right corner of the receipt downward more than 32 points to tear it off, or use Detach receipt from its context menu or accessible controls. A short pull leaves it attached. Drag the detached slip by its top edge to place it on the desktop; close it with its close control or Escape.

Each slip keeps the exact result, language and source passages it had when detached. Copy, Save, Expand and citations continue to use that result after another summary appears. Tearing, moving and closing do not save anything. Save remains explicit, and questions/translations stay in the current session. Closing a slip does not delete a Library entry or reprint it on the radio. Detached slips close when Catecho quits.

## Use the expanded Reader

The expanded window combines readings, book summaries/questions, detailed translation and Library. Resize it for comfortable reading. Closing or collapsing the window does not cancel a running request.

Book import opens scope controls before inference. Choose physical PDF pages, an EPUB chapter, or the whole book; inspect the request estimate before Summarize or Ask. The completed result keeps its original covered range even if you change the next selection.

Library has Readings and Books. Open restores saved text and its result without another AI request. Remove asks for confirmation. Moving between Library and your current reading preserves the in-session book selection and question draft.

## Local acceptance checklist

Use generated or non-sensitive sample material. Do not grant new macOS permissions simply to test the visual change; existing setup is described in [Reader setup](README.md) and [translation setup](TRANSLATION.md).

- Switch Feed → Reader → Feed and confirm the station/story position remains.
- Stage each source with the dial/previous/next; confirm no capture starts until the primary action. Check the language segments after incoming translations and book navigation.
- Read a short copied excerpt; check the unchanged ivory underside, downward feed and joined action strip. Open the full result during the feed.
- Flip to settings while a generated result is pending; verify no paper/actions appear during the return flip.
- Tear a receipt, move it, create another result, then use the old slip's Copy, citations and Expand. Confirm it retains its own content. Close the slip and check that saved items remain.
- Copy a result longer than the paper preview and confirm its full text is present.
- Save a reading, reopen it from Library and confirm it neither calls the AI nor replays the paper animation.
- Open a book, edit a page/chapter selection and question draft, visit Library, then return and confirm both are retained.
- Start another request while a receipt is present; confirm the old receipt stays correctly labelled until a new result is ready. Try Cancel/Retry.
- Translate a selection; check full translation and explanations, staged versus actual output language, Copy translation/Copy all, and absence of Save.
- Try Classic/Flat and English/Chinese UI, resize the expanded window, and use keyboard navigation and Escape.
- Tuck/reveal the radio and open/close settings; confirm no receipt replay and that controls remain above the Dock.

These checks complement fixture tests. They are not evidence that live capture, permissions or providers were exercised by the implementation agent.

## Synthetic verification

Build the integrated app into a fresh output directory, for example `./build.sh dist/reader-candidate`. The production bundle remains `local.littleradio.desktop`, executable `LittleRadio`, version **0.15.1 / 33**. Building does not activate an app; do not overwrite the active app bundle while running fixtures.

Run the focused checks from the repository root:

```sh
./test-reader-workspace.sh
./test-reader-library-model.sh
./test-reader-books-model.sh
./test-reader-radio.sh
./test-reader-detached-receipt.sh
./test-radio-receipt-preview.sh
```

The native scripts need an ordinary macOS desktop session. The citation render check uses Vision OCR only on generated native bitmaps; restricted sandbox Vision initialization can fail, and that is not a passing result. The receipt-preview test requires its final PASS marker, so an early AppKit exit in a restricted session cannot count as a pass. The radio tests deterministically exercise the true Reduce Motion admission branch without changing the user's global accessibility preference.

Render generated content without activating an app window:

```sh
dist/reader-candidate/Catecho.app/Contents/MacOS/LittleRadio \
  --render-receipts /private/tmp/CatechoReceiptAcceptance
```

`coverage.json` maps the 21 radio frames to material, UI language, typed result and layout. The matrix includes all five result kinds; Library; idle, loading and error with a retained receipt; incomplete books; long text and original code; compact and LCD fallback; rest and 45% feed; and active/retiring Screen Area from prior Book/Translation destinations. Expanded frames use the actual workspace views. `code-book-source-1-expanded.png` and `code-translation-source-2-expanded.png` request exact original code blocks on the whitespace-preserving lanes. The renderer awaits bounded native layout stabilization before capturing these frames; exact original code was also checked in fresh and retained native windows. `long-text-expanded.png` checks long prose. `radio-expanded-composition.png` combines the Book radio receipt and its requested original source-1 code; it uses the same native views as the application. Direct-setter Book/Q&A fixture scenes may show Previous result because they retain the preceding synthetic reading lane; normal inference/restore updates the lane. Ordinary short-excerpt readings retain their existing whitespace normalization; Books and Translation preserve original code indentation. Mid-feed geometry is deterministic; a still frame does not prove animation timing.

For interactive checks, `--reader-receipt-preview` uses the real Desktop window coordinator with an integration-disabled Reader, unique preferences/cache, memory libraries and generated providers. Optional `--receipt-scenario article|video|book|partial|question|translation|library|idle|loading|error|long-code|compact|display-only|mid-feed|capture-active|capture-retiring|detached|flip-pending` sets its first scenario. The **Synthetic fixtures** menu selects generated states; its idle choice retains the preceding result and is labelled accordingly; **Print new generated result** starts a synthetic request to exercise the real 1.8-second feed. The menu also has Print new generated result on back and Return to front to exercise pending-print admission after the flip. Source choices cannot read personal selections, clipboard, files or video; Screen Area uses a generated suspended selector. Copy remains an explicit clipboard write. Small-screen layout and static feed overrides are render fixtures; the interactive coordinator uses the actual display and production motion.

GUI acceptance should use a temporary copy with a distinct bundle identifier/display name and `CatechoSyntheticReceiptPreview = true` in its Info.plist. Remove `NSServices` from that fixture copy and ad-hoc sign it before opening. The marker keeps relaunches in fixture mode even without CLI arguments. The reviewed production bundle must contain neither this marker nor identity changes. **Quit receipt preview** exits only the targeted fixture process. Do not quit by a generic Catecho application name.

Fixture mode bypasses production inboxes, capture integrations, hotkeys, Services providers, reset notifications, global mouse monitoring and periodic refresh timers. Settings use the existing inert login-item adapter. It does not grant permissions, register a Chrome host, change the extension or use a live model provider.

The synthetic matrix and behavioral checks establish UI/model integration. Real capture permissions, live Codex output, actual Chrome/Preview menu delivery, VoiceOver and user acceptance are separate checks; earlier stage evidence is retained in its own status documents. Whole-stage review, final signature/resource verification and ZIP delivery are recorded in [current stage status](READER-CONTROLS-STATUS.md).
