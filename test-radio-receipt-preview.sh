#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
RADIO_APP_TEST_SOURCES=()
for file in "$RADIO_SOURCE_DIR"/Sources/App/*.swift; do
    [[ "$(basename "$file")" == Main.swift ]] || RADIO_APP_TEST_SOURCES+=("$file")
done
swiftc "${RADIO_FLAGS[@]}" "${RADIO_LINK_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR"/Sources/Core/*.swift "${RADIO_APP_TEST_SOURCES[@]}" "$RADIO_SOURCE_DIR/Tests/RadioReceiptPreview/main.swift" -o "$RADIO_BUILD_DIR/radio-receipt-preview-tests" -framework AppKit -framework SwiftUI -framework Vision -framework Carbon -framework PDFKit -framework ServiceManagement -framework UserNotifications -Xlinker -weak_framework -Xlinker Translation
RADIO_PREVIEW_TEST_LOG="$RADIO_BUILD_DIR/radio-receipt-preview-tests.log"
"$RADIO_BUILD_DIR/radio-receipt-preview-tests" --reader-receipt-preview | tee "$RADIO_PREVIEW_TEST_LOG"
# Some restricted macOS sessions exit from AppKit initialization with status 0.
# A test run must reach its last assertion group before it counts as a pass.
rg -q '^PASS synthetic typed fixture coverage:' "$RADIO_PREVIEW_TEST_LOG"
