#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR/Sources/Core/ReaderContent.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookContent.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderCodex.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookSummary.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookSummarizer.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookCodex.swift" "$RADIO_SOURCE_DIR/Tests/ReaderBookSummary/main.swift" -o "$RADIO_BUILD_DIR/reader-books-summary-tests"
"$RADIO_BUILD_DIR/reader-books-summary-tests"
