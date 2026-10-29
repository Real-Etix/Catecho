#!/bin/bash
# Sourced after toolchain.sh has established RADIO_FLAGS and build paths.
RADIO_BOOK_VENDOR="$RADIO_SOURCE_DIR/Vendor/ZIPFoundation"
RADIO_BOOK_MODULE="$RADIO_BUILD_DIR/zipfoundation"
mkdir -p "$RADIO_BOOK_MODULE"
RADIO_BOOK_HASH="$(find "$RADIO_BOOK_VENDOR/Sources/ZIPFoundation" -type f -print0 | sort -z | xargs -0 /usr/bin/shasum -a 256; /usr/bin/shasum -a 256 "$RADIO_SOURCE_DIR/book-toolchain.sh"; xcrun swiftc --version 2>&1; printf '%s\n' "${RADIO_FLAGS[@]}")"
RADIO_BOOK_HASH="$(printf '%s' "$RADIO_BOOK_HASH" | /usr/bin/shasum -a 256)"
if [ ! -f "$RADIO_BOOK_MODULE/libZIPFoundation.a" ] || [ ! -f "$RADIO_BOOK_MODULE/source.hash" ] || [ "$(cat "$RADIO_BOOK_MODULE/source.hash")" != "$RADIO_BOOK_HASH" ]; then
    xcrun swiftc "${RADIO_FLAGS[@]}" -swift-version 5 -parse-as-library -O -emit-library -static -emit-module -module-name ZIPFoundation "$RADIO_BOOK_VENDOR"/Sources/ZIPFoundation/*.swift -emit-module-path "$RADIO_BOOK_MODULE/ZIPFoundation.swiftmodule" -o "$RADIO_BOOK_MODULE/libZIPFoundation.a"
    printf '%s\n' "$RADIO_BOOK_HASH" > "$RADIO_BOOK_MODULE/source.hash"
fi
RADIO_FLAGS+=(-I "$RADIO_BOOK_MODULE")
RADIO_LINK_FLAGS+=("$RADIO_BOOK_MODULE/libZIPFoundation.a")
