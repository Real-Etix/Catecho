#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" "${RADIO_LINK_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR"/Sources/Core/Reader*.swift "$RADIO_SOURCE_DIR"/Sources/App/Reader*.swift "$RADIO_SOURCE_DIR/Sources/App/RadioParts.swift" "$RADIO_SOURCE_DIR/Sources/App/RadioPlacement.swift" "$RADIO_SOURCE_DIR/Tests/ReaderDetachedReceipt/main.swift" -o "$RADIO_BUILD_DIR/reader-detached-receipt-tests" -framework AppKit -framework SwiftUI -framework Vision -framework Carbon -framework PDFKit
RADIO_DETACHED_TEST_LOG="$RADIO_BUILD_DIR/reader-detached-receipt-tests.log"
"$RADIO_BUILD_DIR/reader-detached-receipt-tests" | tee "$RADIO_DETACHED_TEST_LOG"
rg -q '^PASS shutdown closes every owned panel' "$RADIO_DETACHED_TEST_LOG"
