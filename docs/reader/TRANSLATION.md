# Translate and understand selected text

Detailed translation is part of the shared Reader in 0.14. [Receipt-stage status](RECEIPT-STATUS.md) records the current integrated build; [translation-stage status](TRANSLATION-STATUS.md) retains the earlier menu setup and acceptance evidence.

## Chrome articles

Select a word, sentence or short passage, then right-click and choose **Translate & Explain with Catecho**. Chrome may group it under **Read with Catecho** and display the label without the ampersand as **Translate Explain with Catecho**. Catecho opens Translation in the shared expanded Reader; summary, book selection and question drafts remain in the same workspace. The radio receipt continues to describe the actual completed result until the translation is ready.

The updated Chrome companion and its native host must both be installed for this command. Use the browser-only package, then follow [the companion setup](../../BrowserExtension/README.md). Reload the extension after an update. If you change its folder/extension ID or the Catecho app path, register the matching native host again.

This first version targets HTTP/S articles. Chrome's built-in PDF viewer is not part of the verified support target; use Preview for PDFs or copy text and choose **Translate Clipboard…** in Catecho.

## Preview PDFs

Use Preview's text selection tool, select readable text, then choose **Services → Translate & Explain with Catecho** from the right-click menu. The command may also appear under **Preview → Services** in the menu bar.

The translation-enabled Catecho app must be registered with macOS Services. If the command is absent, check the Text services under **System Settings → Keyboard → Keyboard Shortcuts → Services** and enable Catecho's entry if available. The delivered build/setup notes identify the app path to register. Quit an older Catecho before switching builds so requests reach the new provider.

Services only passes the selected text to Catecho. Your existing Codex backend creates the translation and explanations; Apple's built-in Translate is a separate action. An image-only PDF or a viewer that does not expose text cannot supply a text selection to this command. No automatic OCR or whole-book import occurs.

## Read the result

The expanded Reader shows a full translation first, then the meaning of the passage and useful explanations of terms, idioms and sentence structure. Ambiguity is stated when the excerpt lacks enough context. Any generated examples are labelled separately from the source. Scroll to the original blocks to compare wording, code and formulas.

The default target is **简体中文**. You can choose **English** or **繁體中文**, then press **Translate**. Changing the language alone does not make another request. Existing results retain the language used to generate them.

**Copy translation** copies the translation. **Copy all** includes the original text and explanations. These are explicit clipboard actions; Catecho does not monitor the clipboard. **Translate Clipboard…** reads text only when you choose it.

## Work, limits and privacy

Each selected excerpt uses one Codex request. Selections are limited to 12,000 UTF-8 bytes, so a Chinese character often takes more than one byte. Oversized selections are rejected with a smaller-passage suggestion rather than shortened silently. No background reading starts from hovering or selecting text alone.

If another Catecho reading job is active or finishing cancellation cleanup, translation waits visibly. **Cancel** stops the active translation. **Clear waiting** removes requests that have not started. Closing the expanded Reader hides it; use Cancel to stop work. **Retry** is explicit. Quit waits for owned processing to clean up.

Only the selected or explicitly copied text is used as context. Nearby paragraphs, unseen pages and the whole article/book are not added. The output is an AI interpretation; source references identify the supplied text but do not prove that every translation or explanation is correct.

Translations stay in the current app session. Existing Save/Library does not save them; copy anything you want to keep. Catecho remembers only your target-language preference. Chrome hands requests through the existing private local inbox, whose files are removed on consumption and whose requests expire after 24 hours on consumption. This temporary handoff is separate from saved reading history.

Inference uses the signed-in Codex CLI and its usage limits. It is not offline. No extra translation account or model download is required.
