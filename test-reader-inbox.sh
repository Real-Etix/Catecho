#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR/Sources/Core/ReaderContent.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderTranslation.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderInbox.swift" "$RADIO_SOURCE_DIR/Tests/ReaderInbox/main.swift" -o "$RADIO_BUILD_DIR/reader-inbox-tests"
"$RADIO_BUILD_DIR/reader-inbox-tests"
