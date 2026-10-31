# Native application work

Follow the root guide. Preserve the existing radio and token dashboard.

- Reader components live in separate `Reader*.swift` files; keep integration changes in `DesktopController`, `Main`, and story actions small.
- UI state and AppKit operations belong on the main actor. Extraction and inference must not block it.
- Capture selected text before showing or focusing Catecho; preserve the previous application's focus where possible.
- Request Accessibility or screen-capture permission only when its capture action needs it. Offer explicit clipboard input when selection cannot be read.
- Screen-region cancellation is normal, not an error. Delete temporary screenshots promptly. OCR sends extracted text only in the first version.
- Keep cancelled or replaced jobs owned until their cleanup finishes. Quit must await reader shutdown before replying to AppKit termination; test parent exit, child processes and temporary files with synthetic jobs.
- Use the existing cream/ink visual language, readable text sizes, keyboard-accessible controls, Escape dismissal and explicit progress/cancel/retry states.
- Native previews must use synthetic data and separate preferences/cache, and must not capture screens or call the AI.
- Reader hardware stages input choices; only an explicit primary action starts capture or inference. Paper visibility follows the completed front-face transition, with stale completion rejection and Reduce Motion support.
- Reuse one casing geometry across idle and printing. Detached receipts own immutable snapshots: Copy, Save, Expand and source focus must target that snapshot, never whichever result became current later. Tearing and moving do not persist content or alter the radio anchor.
- Check Information mode, including Codex, when changing the shared radio layout. Its fixed-height display must reserve space for mode navigation and keep status text and hardware captions inside their surfaces.
- A macOS translation Service must read only its supplied pasteboard, return promptly, and never replace document text. Register the Service only for production. Include an empty `NSRequiredContext` dictionary when no extra filtering is needed so macOS presents the advertised command in Services menus. Target changes stage a request; preserve the actual language of displayed results until an explicit translation finishes.
