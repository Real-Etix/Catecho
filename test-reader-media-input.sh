#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR/Sources/Core/ReaderContent.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderMedia.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderMediaProcess.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderMediaFallback.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderBrowserVideo.swift" "$RADIO_SOURCE_DIR/Sources/App/ReaderMediaInput.swift" "$RADIO_SOURCE_DIR/Tests/ReaderMediaInput/main.swift" -o "$RADIO_BUILD_DIR/reader-media-input-tests" -framework AppKit
"$RADIO_BUILD_DIR/reader-media-input-tests"
