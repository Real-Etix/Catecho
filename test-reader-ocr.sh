#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR/Sources/Core/ReaderContent.swift" "$RADIO_SOURCE_DIR/Sources/App/ReaderTextRecognition.swift" "$RADIO_SOURCE_DIR/Tests/ReaderOCR/main.swift" -o "$RADIO_BUILD_DIR/reader-ocr-tests" -framework Vision -framework CoreText -framework ImageIO
"$RADIO_BUILD_DIR/reader-ocr-tests"
