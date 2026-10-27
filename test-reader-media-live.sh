#!/bin/bash
# Explicit integration smoke: generates speech, uses installed runtime; --codex invokes the signed-in provider.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/toolchain.sh"
swiftc "${RADIO_FLAGS[@]}" -parse-as-library "$RADIO_SOURCE_DIR"/Sources/Core/ReaderContent.swift "$RADIO_SOURCE_DIR"/Sources/Core/ReaderMedia*.swift "$RADIO_SOURCE_DIR"/Sources/Core/ReaderCodex.swift "$RADIO_SOURCE_DIR"/Tests/ReaderMediaIntegration/main.swift -o "$RADIO_BUILD_DIR/reader-media-integration"
MEDIA_TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/CatechoMediaIntegration.XXXXXX")
trap 'rm -rf "$MEDIA_TEST_DIR"' EXIT
/usr/bin/say -v Samantha -o "$MEDIA_TEST_DIR/synthetic.aiff" 'Binary search repeatedly divides a sorted list in half. This is a synthetic test of local speech transcription.'
MEDIA_RUNTIME="${READER_MEDIA_RUNTIME:-$HOME/Library/Application Support/CatechoReader/MediaRuntime}"
MEDIA_WORKER="${READER_MEDIA_WORKER:-$RADIO_SOURCE_DIR/ReaderMedia/worker.py}"
MEDIA_ARGS=("$MEDIA_TEST_DIR/synthetic.aiff" "$MEDIA_RUNTIME" "$MEDIA_WORKER")
if [ "${1:-}" = --codex ]; then MEDIA_ARGS+=("${READER_CODEX_PATH:-$HOME/.local/bin/codex}")
elif [ "$#" -ne 0 ]; then echo 'Usage: test-reader-media-live.sh [--codex]' >&2; exit 2; fi
"$RADIO_BUILD_DIR/reader-media-integration" "${MEDIA_ARGS[@]}"
