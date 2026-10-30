# Browser companion

Follow the root guide. This directory is a plain Manifest V3 extension plus a Python-standard-library native host; avoid a frontend build system.

- Load/distribute the browser-only folder from `python3 -B package-browser-extension.py`, not the mixed source directory. Keep its asset allowlist current. Python test commands must disable bytecode for child processes too; Chrome rejects `__pycache__` directories.
- Preserve `activeTab`, `scripting`, `contextMenus`, and `nativeMessaging`. For explicitly submitted video jobs only, optional host access may cover YouTube, Bilibili and its subtitle CDN as listed in the Chrome-video design. No every-site access, passive capture, cookies, browser history, debugger permission or remote scripts.
- Text capture starts from a browser action, context-menu command or declared shortcut. A user-submitted Catecho video link may start a one-shot Chrome job through the private native bridge. Read only that video; keep cookies in Chrome and leave login/verification to the user. Follow `docs/superpowers/specs/2026-10-27-chrome-video.md` for ownership, limits and cancellation. Never imply page text includes video/audio or hidden document pages.
- For text capture, send the shared schema-version-1 capture JSON. Video jobs use the separately versioned request/transcript contract in the design. Keep byte limits consistent with `ReaderCapture` in Swift.
- Detailed translation sends only context-menu `selectionText` in its explicit `translation-request` envelope. Never fall back to whole-page capture. Keep selection and envelope byte limits consistent with the Swift translation contract; unknown typed messages must reject instead of becoming legacy summaries.
- Native message framing is length-prefixed little-endian UTF-8 JSON. Bound before allocating. stdout is protocol-only; diagnostics must not include source text.
- The native host writes atomically into the private CatechoReader inbox or the explicitly claimed BrowserJobs directory. Validate again before publishing. Never pass source content to a shell or command argument.
- Installation is explicit, scoped to the chosen browser/extension ID and app path. Tests use temporary directories; never register with the user's real browser during tests.
- Test: `PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s BrowserExtension/tests -p 'test_*.py'`; `node --test BrowserExtension/tests/*.test.mjs`.
