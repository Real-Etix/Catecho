#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
RUNTIME="$HOME/Library/Application Support/CatechoReader/MediaRuntime"
if [ "${1:-}" = --runtime ]; then RUNTIME=$2; shift 2; fi
if [ "${1:-}" = --node ]; then NODE=$2; shift 2; fi
[ "$#" -eq 0 ] || { echo 'Usage: setup-reader-media.sh [--runtime PATH] [--node PATH]' >&2; exit 2; }
PYTHON=${PYTHON:-/opt/homebrew/opt/python@3.12/libexec/bin/python3}
NODE=${NODE:-$(command -v node || true)}
[ -n "$NODE" ] && [ -x "$NODE" ] || { echo 'Node 22 or newer is required; use --node PATH or set NODE.' >&2; exit 1; }
NODE=$("$PYTHON" -c 'import pathlib,sys; print(pathlib.Path(sys.argv[1]).resolve())' "$NODE")
"$PYTHON" -c 'import subprocess,sys; v=subprocess.check_output([sys.argv[1],"--version"],text=True,timeout=10).strip(); assert v.startswith("v") and int(v[1:].split(".")[0])>=22,"Node 22 or newer is required"' "$NODE"
FFMPEG=$(command -v ffmpeg || true)
[ -n "$FFMPEG" ] && [ -x "$(dirname "$FFMPEG")/ffprobe" ] || { echo 'Install FFmpeg and ffprobe before setup.' >&2; exit 1; }
mkdir -p "$RUNTIME"
RUNTIME=$(CDPATH= cd -- "$RUNTIME" && pwd)
rm -f "$RUNTIME/config.json"
"$PYTHON" -m venv "$RUNTIME/venv"
PIP_CACHE_DIR="$RUNTIME/pip-cache" "$RUNTIME/venv/bin/python3" -m pip install --disable-pip-version-check -r "$ROOT/ReaderMedia/requirements.txt"
HF_HOME="$RUNTIME/huggingface" HF_HUB_DISABLE_TELEMETRY=1 "$RUNTIME/venv/bin/python3" "$ROOT/ReaderMedia/setup_runtime.py" "$RUNTIME" "$FFMPEG" "$NODE"
