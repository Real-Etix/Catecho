#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" -parse-as-library \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderContent.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderMedia.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookContent.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookSummary.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderLibrary.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderLibraryStore.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderPrivateRecordFiles.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookLibrary.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookStore.swift" \
    "$RADIO_SOURCE_DIR/Tests/ReaderBookStore/main.swift" -o "$RADIO_BUILD_DIR/reader-books-store-tests"
"$RADIO_BUILD_DIR/reader-books-store-tests"
