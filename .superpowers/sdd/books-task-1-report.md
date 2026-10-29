# Task 1 — source contracts and owned extraction

Base: `ec24578`; branch `feat/reader-books`; 2026-10-29. Existing linked checkout reused. Only the assigned extraction/dependency/test files and this report are included in the task commit. Root-owned guidance/status changes are preserved separately.

## Delivered

- Exact agreed Codable/Sendable document/section/unit/source contracts and extracting protocol. Validation checks schema, metadata/array/text/encoded limits, ordered contiguous IDs and relationships. Sorted-key validated SHA-256 identity excludes input filenames, paths and timestamps. Empty units retain explicit coverage; oversized blocks split at Unicode scalar boundaries without dropping text, including long whitespace runs.
- PDFKit text/physical-page extraction, encrypted/password-protected rejection, monotonic usable top-level bookmark chapters, or explicit 20-page fallback sections. Every physical page is a unit, including blank pages. No rendering/OCR.
- Original ZIPFoundation module pinned below. Header preflight rejects ZIP64/multipart/unsafe names, traversal, symlinks, encryption and ambiguous/duplicate entries before archive iteration. ZIPFoundation streams every entry through advertised/actual per-entry and aggregate caps with CRC verification; nothing is unzipped onto the filesystem.
- EPUB2/3 container/package/spine reading in declared order; linear/nav exclusions, XHTML headings/navigation/NCX titles, Chinese/English/code preservation, textless units, missing/unsupported document rejection, DRM reading-resource refusal and harmless font-obfuscation allowance. External entities are disabled and entity declarations abort parsing, including UTF-16 without a BOM. No remote resource fetching or script execution. Linked CSS is scoped per document; simple hidden selectors/attributes/inline rules are excluded, while unsupported hiding selectors/CSS imports and remote stylesheets fail explicitly. EPUB3 navigation deterministically precedes compatibility NCX across helper processes.
- Owned importer snapshots only regular chosen files with bounded 64 MiB reads into a 0700 private job directory (0600 snapshot). It launches the exact executable with argv, isolated HOME/TMPDIR, an owned process group, bounded 256 KiB diagnostics and 16 MiB result JSON, timeout and cancellation. All completion/error/cancellation paths stop/reap descendants before removing transient files. Errors crossing the helper boundary are typed sanitized codes, with bounded versioned envelopes including size overhead.
- `runHelperIfRequested()` is provided and dispatched first by the focused test executable. Production Main wiring remains Task 4; no UI/app launch was added.
- Hash-keyed local static module build, include/link flag integration, SwiftPM local source target, and app-bundle license/privacy resource copying. The two existing wildcard native test scripts now use the link flags.

## Upstream pin and provenance

Official repository: https://github.com/weichsel/ZIPFoundation . Version `0.9.20`; annotated tag object `86fc841708997c5bce8545e23845125f4eb28493`; resolved immutable commit `22787ffb59de99e5dc1fbfe80b19c97a904ad48d` (confirmed through official `git ls-remote`). Official commit archive SHA-256: `ba757a26a7a7cdad2729e0f19b24aace24f7a06264fed0ba69afb6bb1e1091c3`.

`Vendor/ZIPFoundation/UPSTREAM.md` records origin/version/hash/license. All 25 copied upstream files are unchanged and match `original-sha256.json`; MIT LICENSE and upstream privacy manifest are retained. Sources use Apple's Compression framework on macOS. No dependency fetch occurs at app runtime.

## RED → GREEN evidence

- Required initial extraction assertions: RED because `Sources/Core/ReaderBook*.swift` did not exist; repeated after writing synthetic fixtures/tests before implementation. GREEN covers `[1,2]` spine units, first source unit 1 and exact `    return midpoint` indentation.
- Initial focused GREEN: seven groups including extraction, limits, PDF source attribution, validation/identity, real helper transport, timeout/cancellation and descendant/private-directory cleanup.
- Concrete self-review regressions: RED on a whitespace-only segment inside an oversized code block (`invalidDocument`), compound hidden CSS (visible SECRET fixture), case-folded duplicate XML attributes (Dictionary duplicate-key crash), and UTF-16LE entity declaration without BOM (unexpected acceptance). Each received a targeted fix and subsequent GREEN.
- Additional focused RED → GREEN: typed envelope encoder missing before implementation; unused stylesheet hid another chapter's text; nav+NCX titles varied across helper processes. The last regression now verifies eight separate helper launches produce EPUB3 navigation titles.
- Fixture correction: PDFKit's writer creates a blank page from an empty PDFDocument; replaced that test input with a generated genuinely zero-page PDF. No production behavior was changed for this fixture correction.
- Final `./test-reader-books-extraction.sh`: PASS eight groups (synthetic fixtures only): EPUB order/languages/nav+NCX/hidden content/code; malformed/unsafe/DRM/archive errors and font obfuscation; advertised/actual caps, exact text limit and lossless Unicode/whitespace splitting; physical PDF page coverage/bookmark/fallback/encryption/bounds; document identity/validation/bounded envelopes; helper transport/snapshot symlink refusal; timeout/cancellation cleanup; bounded/malformed/versioned/symlinked outputs, snapshot permissions and launcher-exit descendant cleanup.
- `./test-reader-library-model.sh`: PASS seven groups after module/link integration, preserving saved reading behavior.
- `./test-reader-shutdown.sh`: PASS production shutdown contract and after-parent-exit descendant/temp cleanup after module/link integration.
- Hash verification: PASS all 25 original upstream files. Shell syntax checks and authored-file staged diff checks: PASS. Full staged whitespace check reports two unchanged upstream trailing-whitespace lines (`Sources/CZLib/shim.h:11`, `Sources/ZIPFoundation/FileManager+ZIP.swift:358`); retained verbatim so recorded upstream hashes remain valid. Updated Package.swift type-check using repo toolchain flags: PASS.

The process-inspection tests required normal process access because the development sandbox blocks `/bin/ps`; extraction/helper transport checks passed in the sandbox before that boundary. No automatic approval rejection occurred. No personal books, saved readings, browser profiles, real captures or provider requests were used.

## Verification limit / self-review boundaries

`swift package dump-package` fails on this machine when linking an undefined `PackageDescription.Package.__allocating_init` symbol. The identical failure was independently reproduced with unchanged HEAD Package.swift in a private `/tmp` baseline and isolated project caches. Manifest type-check and native static-module compilation pass; a complete SwiftPM build is not claimed. No blanket app build, normal app launch/quit, server, installation, merge or push was performed. `dist/library-preview` is untouched.

ZIP64/multipart EPUBs, unsupported XHTML graphics/embedded markup, CSS imports/complex hidden selectors, OCR, formula/layout reconstruction and encrypted reading documents fail explicitly or remain outside the approved text-extraction scope. PDF outline handling uses a consistent top-level monotonic chapter level; malformed/non-monotonic outlines fall back to physical page ranges. Cancellation cleanup covers the owned process group and graceful application lifecycle; forced kill/power loss cannot execute cleanup. Task 4 still must invoke the helper before NSApplication creation and expose explicit import actions/coverage.

## Review fix wave — structural whitespace, CSS coverage and printed labels

Addressed the two Important findings in `books-task-1-review.md`, plus the approved printed-page-label clarification supplied by the coordinator. No upstream or root-owned guidance/status files were changed.

- Spine RED: the generated pretty-printed OPF threw `malformedEPUB`. Fix: ignore only whitespace-only `#text` children at the spine boundary; unexpected elements/non-whitespace text still fail. GREEN asserts identical compact/formatted document identity, unit order and text.
- CSS RED: `.chapter { display:none; } .chapter { display:block; }` omitted `Visible chapter text` (`csslater` assertion failed). Replaced the hidden-selector set with a bounded flat-rule interpreter for supported simple selectors/declarations: document order, declaration order, selector specificity, inline styles and `!important` determine each visibility property's winner. Comment/quote-aware tokenization recognizes exact property/value syntax, so custom properties and quoted `display:none` strings do not hide reading text. Linked/style element order follows the XHTML document.
- Unsupported conditional/nested at-rules, conditional `media` attributes, CSS-wide resets, variable values, complex visibility values/selectors and mixed inherited visibility hide/show combinations receive explicit `unsupportedMarkup`. These constructs are not flattened or silently treated as complete source coverage. This intentionally remains a limited extraction interpreter, not a browser layout engine.
- PDF RED: the synthetic PDF with printed labels `ii`, `iii`, `iv` lacked its label in the third locator. Fix: append a meaningful differing `PDFPage.label` within the existing 1,024-byte locator bound, e.g. `Page 3 (label iv)`; physical `pageNumber` remains `[1,2,3]`. Oversized labels fail explicitly; default physical-number labels are not duplicated.

Focused final command: `./test-reader-books-extraction.sh` (normal process inspection for the existing synthetic ownership checks), exit 0:

```text
PASS pretty-printed spine preserves text/identity and rejects unexpected structural content
PASS CSS visible overrides, specificity, document/declaration order, exact syntax and explicit condition rejection
PASS EPUB source map, spine order, Chinese/English, navigation/NCX titles, hidden text and indentation
PASS unsafe/malformed/encrypted EPUBs rejected; font obfuscation and textless units supported
PASS archive/text caps, exact limit, Unicode splitting without text loss
PASS PDF printed labels accompany unchanged physical page numbers
PASS PDF exact physical pages, textless coverage, outline/fallback ranges, encryption and bounds
PASS document validation, stable path-free identity and bounded typed envelopes
PASS owned helper transport, validated document and input symlink refusal
PASS timeout and Task cancellation await descendants and private-directory cleanup
PASS bounded/sanitized helper failures, output limits, snapshot privacy and parent-exit cleanup
```

Self-review checked normal/important and inline/stylesheet precedence, declaration and XHTML resource order, specificity, exact custom-property/quoted-string handling, unsupported condition rejection, and unchanged physical PDF numbering/source coverage. `git diff --check` passed for this authored fix wave. No unrelated suites, whole-app build, app launch or personal sources were used. Remaining CSS limitations above fail explicitly and do not claim successful full-text coverage.

## Final integrated-tree test-entry-point fix

Base `1e4aee8`. Addressed the sole P2 finding in `books-final-review.md` without production changes. On the integrated tree, `./test-reader-books-extraction.sh` first failed with exit 1: the `ReaderBook*.swift` wildcard included summarization/store sources without their dependency closure (`ReaderBookCodex.swift`/`ReaderBookSummary.swift` could not find `ReaderSummary` and `ReaderCodex`).

Replaced only that script's wildcard with the original five extraction inputs: `ReaderBookContent.swift`, `ReaderBookExtraction.swift`, `ReaderBookPDF.swift`, `ReaderBookEPUB.swift`, `ReaderBookImport.swift`. Existing flags, fixture generation, test main, framework links and cleanup remain unchanged.

GREEN: `./test-reader-books-extraction.sh` with normal process inspection, exit 0, exact 11-group output:

```text
PASS pretty-printed spine preserves text/identity and rejects unexpected structural content
PASS CSS visible overrides, specificity, document/declaration order, exact syntax and explicit condition rejection
PASS EPUB source map, spine order, Chinese/English, navigation/NCX titles, hidden text and indentation
PASS unsafe/malformed/encrypted EPUBs rejected; font obfuscation and textless units supported
PASS archive/text caps, exact limit, Unicode splitting without text loss
PASS PDF printed labels accompany unchanged physical page numbers
PASS PDF exact physical pages, textless coverage, outline/fallback ranges, encryption and bounds
PASS document validation, stable path-free identity and bounded typed envelopes
PASS owned helper transport, validated document and input symlink refusal
PASS timeout and Task cancellation await descendants and private-directory cleanup
PASS bounded/sanitized helper failures, output limits, snapshot privacy and parent-exit cleanup
```

`bash -n test-reader-books-extraction.sh` and `git diff --check`: exit 0. Self-review confirmed an explicit extraction-only source closure and unchanged runtime fixture/process ownership checks. No production source, upstream file, built/signed preview artifact or root-owned documentation was changed; no rebuild, app launch, unrelated suite or personal data access occurred. Only the test script is committed; these appended acceptance notes remain for the coordinator's documentation handoff.
