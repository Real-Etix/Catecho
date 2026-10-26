#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR/Sources/Core/ReaderContent.swift" "$RADIO_SOURCE_DIR/Sources/Core/ReaderCodex.swift" "$RADIO_SOURCE_DIR/Tests/ReaderCore/main.swift" -o "$RADIO_BUILD_DIR/reader-tests"
"$RADIO_BUILD_DIR/reader-tests"
