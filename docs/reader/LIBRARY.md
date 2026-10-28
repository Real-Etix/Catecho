# Saved readings on this Mac

The library preview adds explicit saving to Context Reader. It uses local storage; Karakeep connection and synchronization are later stages. Build/acceptance status is recorded in [LIBRARY-STATUS.md](LIBRARY-STATUS.md).

## Save and revisit

1. Read a passage, page or media transcript and wait for its summary.
2. Choose **Save** to retain the captured text, TLDR, cited key points, source link, output-language choice and save date.
3. Open **Library** to find saved readings. Search matches titles, links, source text and summaries, including Chinese.
4. Open an item to see the saved result. This does not browse the source, transcribe again or call Codex. Video timestamp links continue to point to the original source.
5. Return to the current reading with **Reader**. Use **Remove** and its confirmation dialog to delete a saved item from this Mac. The original website or media file is unaffected.

Saving the same captured text, summary and language twice creates one item. A different summary or output language can be saved separately. **Retry** or changing Output requests a new summary through Codex; simply reopening an item does not.

## Storage and limits

The library lives at `~/Library/Application Support/CatechoReader/Library`. Saving is optional and manual. Reading a new source does not save it automatically. Saved text remains there after Catecho quits; unsaved results remain only in the reader's memory. Original audio, video and screenshot files are not added to the library.

This stage has limits of 500 items and 64 MiB of stored records, with at most 1 MiB per record. Existing capture/summary limits still apply. A full library asks you to remove items; it never silently discards old readings. Damaged or newer-format records are kept on disk and reported as unreadable instead of being overwritten.

The files have private user permissions but are not independently encrypted by Catecho. Local storage is not a backup or synchronization service. Keep the Library folder in your own backup process if the saved readings matter to you. Removal deletes the saved record; the app does not currently offer a trash or restore interface.

Summaries remain interpretations of the saved excerpt. Citation numbers identify saved passages and do not independently verify their claims. Local speech transcription can contain recognition errors.

## Implementation and reuse

The native library uses original Catecho glue code with macOS Foundation and CryptoKit. It does not embed or fork Karakeep. Its storage interface is separate from presentation to leave room for an optional Karakeep adapter later. No new server, account, package installation or AI backend is required for local saving.

## Synthetic verification

Tests inject temporary directories and synthetic English/Chinese source material:

```sh
./test-reader-library.sh
./test-reader-library-model.sh
```

The release preview is built separately from the working media preview. Consult the status record for the verified build path, render evidence and remaining manual checks.
