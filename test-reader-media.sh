#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR/Sources/Core/ReaderContent.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderMedia.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderMediaProcess.swift" "$RADIO_SOURCE_DIR/Tests/ReaderMediaCore/main.swift" -o "$RADIO_BUILD_DIR/reader-media-tests"
"$RADIO_BUILD_DIR/reader-media-tests"
