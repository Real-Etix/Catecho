#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
RADIO_APP_TEST_SOURCES=()
for file in "$RADIO_SOURCE_DIR"/Sources/App/*.swift; do
    [[ "$(basename "$file")" == Main.swift ]] || RADIO_APP_TEST_SOURCES+=("$file")
done
swiftc "${RADIO_FLAGS[@]}" "${RADIO_LINK_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR"/Sources/Core/*.swift "${RADIO_APP_TEST_SOURCES[@]}" "$RADIO_SOURCE_DIR/Tests/ReaderRadio/main.swift" -o "$RADIO_BUILD_DIR/reader-radio-tests" -framework AppKit -framework SwiftUI -framework Vision -framework Carbon -framework PDFKit -framework ServiceManagement -framework UserNotifications -Xlinker -weak_framework -Xlinker Translation
"$RADIO_BUILD_DIR/reader-radio-tests"
