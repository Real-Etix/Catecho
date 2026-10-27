#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
RUNTIME="$HOME/Library/Application Support/CatechoReader/MediaRuntime"
if [ "${1:-}" = --runtime ]; then RUNTIME=$2; shift 2; fi
[ "$#" -eq 0 ] || { echo 'Usage: setup-reader-media.sh [--runtime PATH]' >&2; exit 2; }
PYTHON=${PYTHON:-/opt/homebrew/opt/python@3.12/libexec/bin/python3}
FFMPEG=$(command -v ffmpeg || true)
[ -n "$FFMPEG" ] && [ -x "$(dirname "$FFMPEG")/ffprobe" ] || { echo 'Install FFmpeg and ffprobe before setup.' >&2; exit 1; }
mkdir -p "$RUNTIME"
RUNTIME=$(CDPATH= cd -- "$RUNTIME" && pwd)
rm -f "$RUNTIME/config.json"
"$PYTHON" -m venv "$RUNTIME/venv"
PIP_CACHE_DIR="$RUNTIME/pip-cache" "$RUNTIME/venv/bin/python3" -m pip install --disable-pip-version-check -r "$ROOT/ReaderMedia/requirements.txt"
HF_HOME="$RUNTIME/huggingface" HF_HUB_DISABLE_TELEMETRY=1 "$RUNTIME/venv/bin/python3" "$ROOT/ReaderMedia/setup_runtime.py" "$RUNTIME" "$FFMPEG"
