#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" "${RADIO_LINK_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR"/Sources/Core/Reader*.swift "$RADIO_SOURCE_DIR"/Sources/App/Reader*.swift "$RADIO_SOURCE_DIR/Sources/App/RadioParts.swift" "$RADIO_SOURCE_DIR/Sources/App/RadioPlacement.swift" "$RADIO_SOURCE_DIR/Tests/ReaderBookQuestionModel/main.swift" -o "$RADIO_BUILD_DIR/reader-book-question-model-tests" -framework AppKit -framework SwiftUI -framework Vision -framework Carbon -framework PDFKit
"$RADIO_BUILD_DIR/reader-book-question-model-tests"
