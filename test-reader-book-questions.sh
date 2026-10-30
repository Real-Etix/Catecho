#!/bin/bash
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" -parse-as-library \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderContent.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookContent.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookSummary.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderCodex.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookQuestion.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookQuestioner.swift" \
    "$RADIO_SOURCE_DIR/Sources/Core/ReaderBookQuestionCodex.swift" \
    "$RADIO_SOURCE_DIR/Tests/ReaderBookQuestions/main.swift" \
    -o "$RADIO_BUILD_DIR/reader-book-questions-tests"
"$RADIO_BUILD_DIR/reader-book-questions-tests"
