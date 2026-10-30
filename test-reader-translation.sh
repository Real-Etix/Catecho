#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" -parse-as-library \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderContent.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderCodex.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderTranslation.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderTranslationCodex.swift" \
    "$RADIO_SOURCE_DIR/Tests/ReaderTranslation/main.swift" \
    -o "$RADIO_BUILD_DIR/reader-translation-tests"
"$RADIO_BUILD_DIR/reader-translation-tests"
