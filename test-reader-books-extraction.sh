#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
RADIO_BOOK_EXTRACTION_SOURCES=(
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookContent.swift"
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookExtraction.swift"
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookPDF.swift"
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookEPUB.swift"
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookImport.swift"
)
swiftc "${RADIO_FLAGS[@]}" "${RADIO_LINK_FLAGS[@]}" -parse-as-library "${RADIO_BOOK_EXTRACTION_SOURCES[@]}" "$RADIO_SOURCE_DIR/Tests/ReaderBookExtraction/main.swift" -o "$RADIO_BUILD_DIR/reader-books-extraction-tests" -framework PDFKit -framework AppKit
RADIO_BOOK_FIXTURES="$(mktemp -d -t catecho-books-fixtures)"
trap 'rm -rf "$RADIO_BOOK_FIXTURES"' EXIT
python3 "$RADIO_SOURCE_DIR/Tests/ReaderBookExtraction/fixtures.py" "$RADIO_BOOK_FIXTURES"
"$RADIO_BUILD_DIR/reader-books-extraction-tests" "$RADIO_BOOK_FIXTURES"
