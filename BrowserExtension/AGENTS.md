# Browser companion

Follow the root guide. This directory is a plain Manifest V3 extension plus a Python-standard-library native host; avoid a frontend build system.

- Load/distribute the browser-only folder from `python3 -B package-browser-extension.py`, not the mixed source directory. Keep its asset allowlist current. Python test commands must disable bytecode for child processes too; Chrome rejects `__pycache__` directories.
- Request `activeTab`, `scripting`, `contextMenus`, and `nativeMessaging` only. No persistent access to every website, passive capture, cookies, browser history, or remote script dependencies.
- Capture only from a browser action, a context-menu command or the declared shortcut. Use rendered selection/article text. Do not imply page text includes video/audio or hidden document pages.
- Send the shared schema-version-1 capture JSON. Keep byte limits consistent with `ReaderCapture` in Swift.
- Native message framing is length-prefixed little-endian UTF-8 JSON. Bound before allocating. stdout is protocol-only; diagnostics must not include source text.
- The native host writes atomically into the private CatechoReader inbox. Validate again before enqueueing. Never pass source content to a shell or command argument.
- Installation is explicit, scoped to the chosen browser/extension ID and app path. Tests use temporary directories; never register with the user's real browser during tests.
- Test: `PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s BrowserExtension/tests -p 'test_*.py'`; `node --test BrowserExtension/tests/*.test.mjs`.
